#!/usr/bin/env python3
"""
WPTangToc OLS - Enterprise Interactive PTY Test Driver for BATS
================================================================
Chạy menu / script tương tác Bash trong Pseudo-Terminal (PTY) thật
hoặc chế độ pipe đóng stdin (--stdin-eof) mà không cần expect/tmux.

Các bước (--step):
  WAIT:<regex>[:<timeout_s>]  Đợi khớp regex trên phần output MỚI (incremental cursor)
  SENDLINE:<text>             Gửi text kèm ký tự xuống dòng (\n)
  SEND:<text>                 Gửi chuỗi thô (hỗ trợ \r \n \t \x03 \x04)
  SLEEP:<sec>                 Chờ ngắn nhưng vẫn đọc output để bắt infinite loop
  CTRL_C                      Gửi Ctrl+C (\x03)
  EOF                         Gửi Ctrl+D (\x04) trên PTY
  HUP                         Gửi SIGHUP tới process group (giả lập đứt SSH)
  CHECK_NO_NESTED_BASH[:<N>]  Đọc /proc (cmdline/exe/comm) kiểm tra không quá N shell con rò rỉ (mặc định 0)

Exit codes:
  0..123 : Mã thoát thật của tiến trình đích
  124    : Timeout (treo chờ read hoặc quá tổng --timeout)
  125    : Infinite Loop (output vượt ngưỡng --max-bytes)
  126    : Lỗi kiểm tra bước (CHECK_NO_NESTED_BASH phát hiện tiến trình con rò rỉ)
  2      : Sai tham số dòng lệnh
"""

import argparse
import codecs
import errno
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

ANSI_RE = re.compile(
    r"\x1b\[[0-?]*[ -/]*[@-~]"
    r"|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"
    r"|\x1b[@-Z\\-_]"
)


def strip_ansi(text: str) -> str:
    return ANSI_RE.sub("", text).replace("\r\n", "\n").replace("\r", "\n")


def set_winsize(fd: int, rows: int, cols: int) -> None:
    try:
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    except OSError:
        pass


def close_extra_fds() -> None:
    try:
        max_fd = os.sysconf("SC_OPEN_MAX")
        if max_fd <= 0 or max_fd > 65536:
            max_fd = 4096
    except (ValueError, OSError):
        max_fd = 4096
    os.closerange(3, max_fd)


def kill_pgroup(pid: int) -> None:
    try:
        os.killpg(pid, signal.SIGTERM)
    except OSError:
        return

    deadline = time.monotonic() + 1.0
    while time.monotonic() < deadline:
        try:
            wpid, _ = os.waitpid(pid, os.WNOHANG)
            if wpid == pid:
                return
        except ChildProcessError:
            return
        time.sleep(0.05)

    try:
        os.killpg(pid, signal.SIGKILL)
    except OSError:
        pass
    try:
        os.waitpid(pid, 0)
    except ChildProcessError:
        pass


def get_descendant_comms(root_pid: int) -> list:
    children_map = {}
    comm_map = {}
    try:
        for entry in os.listdir("/proc"):
            if not entry.isdigit():
                continue
            pid = int(entry)
            try:
                with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as f:
                    stat_str = f.read()
                lparen = stat_str.find("(")
                rparen = stat_str.rfind(")")
                if lparen == -1 or rparen == -1:
                    continue
                comm = stat_str[lparen + 1 : rparen]
                rest = stat_str[rparen + 2 :].split()
                ppid = int(rest[1])
                children_map.setdefault(ppid, []).append(pid)
                comm_map[pid] = comm
            except OSError:
                continue
    except OSError:
        return []

    found = []
    stack = list(children_map.get(root_pid, []))
    visited = {root_pid}
    while stack:
        cur = stack.pop()
        if cur in visited:
            continue
        visited.add(cur)
        found.append((cur, comm_map.get(cur, "?")))
        stack.extend(children_map.get(cur, []))
    return found


def get_descendant_shells(root_pid: int) -> list:
    """Trả về danh sách các tiến trình con/cháu là shell (bash/sh/dash) dựa trên cmdline, exe và comm."""
    shell_names = ("bash", "sh", "dash")
    shells = []
    for pid, comm in get_descendant_comms(root_pid):
        argv0 = ""
        cmdline_preview = ""
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                raw_cmd = f.read()
            if raw_cmd:
                parts = [p.decode("utf-8", errors="replace") for p in raw_cmd.split(b"\x00") if p]
                if parts:
                    argv0 = os.path.basename(parts[0]).lstrip("-")
                    cmdline_preview = " ".join(parts[:3])
        except OSError:
            pass

        exe_base = ""
        try:
            exe_base = os.path.basename(os.path.realpath(f"/proc/{pid}/exe"))
        except OSError:
            pass

        if comm in shell_names or argv0 in shell_names or exe_base in shell_names:
            shells.append((pid, comm, cmdline_preview or exe_base or comm))
    return shells


HEX_ESC_RE = re.compile(r"\\(x[0-9a-fA-F]{2}|r|n|t|\\)")


def decode_escapes(s: str) -> bytes:
    r"""Giải mã raw byte (\xHH, \r, \n, \t, \\) mà vẫn giữ nguyên ký tự UTF-8."""
    out = bytearray()
    pos = 0
    for m in HEX_ESC_RE.finditer(s):
        if m.start() > pos:
            out.extend(s[pos : m.start()].encode("utf-8"))
        tok = m.group(1)
        if tok == "r":
            out.append(0x0D)
        elif tok == "n":
            out.append(0x0A)
        elif tok == "t":
            out.append(0x09)
        elif tok == "\\":
            out.append(0x5C)
        elif tok.startswith("x"):
            out.append(int(tok[1:], 16))
        pos = m.end()
    if pos < len(s):
        out.extend(s[pos:].encode("utf-8"))
    return bytes(out)


def run_stdin_eof_mode(cmd: list, env: dict, timeout: float, max_bytes: int, raw: bool) -> int:
    """Chạy tiến trình với stdin đóng ngay (pipe EOF) để bắt lỗi while-read loop ăn 100% CPU."""
    r_out, w_out = os.pipe()
    r_in, w_in = os.pipe()
    os.close(w_in)

    pid = os.fork()
    if pid == 0:
        try:
            os.setsid()
            os.dup2(r_in, 0)
            os.dup2(w_out, 1)
            os.dup2(w_out, 2)
            close_extra_fds()
            os.execvpe(cmd[0], cmd, env)
        except Exception as exc:
            os.write(2, f"[PTY-EXEC-ERROR] {exc}\n".encode("utf-8", errors="replace"))
            os._exit(127)

    os.close(r_in)
    os.close(w_out)
    decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
    chunks = []
    total_bytes = 0
    deadline = time.monotonic() + timeout
    exited = False

    def flush_out() -> None:
        tail = decoder.decode(b"", final=True)
        if tail:
            chunks.append(tail)
        full = "".join(chunks)
        sys.stdout.write(full if raw else strip_ansi(full))
        sys.stdout.flush()

    try:
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                kill_pgroup(pid)
                exited = True
                flush_out()
                sys.stderr.write(f"[PTY-ERROR] GLOBAL_TIMEOUT ({timeout}s) ở chế độ --stdin-eof\n")
                return 124
            try:
                rlist, _, _ = select.select([r_out], [], [], min(rem, 0.1))
            except InterruptedError:
                continue
            if rlist:
                data = os.read(r_out, 4096)
                if not data:
                    break
                total_bytes += len(data)
                chunks.append(decoder.decode(data, final=False))
                if total_bytes > max_bytes:
                    kill_pgroup(pid)
                    exited = True
                    flush_out()
                    sys.stderr.write(
                        f"[PTY-ERROR] INFINITE_LOOP_DETECTED (>{max_bytes} bytes) khi stdin EOF\n"
                    )
                    return 125

        _, st = os.waitpid(pid, 0)
        exited = True
        rc = (
            os.WEXITSTATUS(st)
            if os.WIFEXITED(st)
            else (128 + os.WTERMSIG(st) if os.WIFSIGNALED(st) else 1)
        )
        flush_out()
        return rc
    finally:
        try:
            os.close(r_out)
        except OSError:
            pass
        if not exited:
            kill_pgroup(pid)


def main() -> int:
    parser = argparse.ArgumentParser(description="Interactive PTY driver for BATS")
    parser.add_argument("--timeout", type=float, default=15.0)
    parser.add_argument("--max-bytes", type=int, default=262144)
    parser.add_argument("--rows", type=int, default=40)
    parser.add_argument("--cols", type=int, default=120)
    parser.add_argument("--term", default=None, help="Ghi đè TERM (dùng 'UNSET' để xóa TERM)")
    parser.add_argument("--unset-ci", action="store_true", help="Xóa CI và GITHUB_ACTIONS")
    parser.add_argument("--stdin-eof", action="store_true", help="Chạy với pipe stdin đóng ngay (bắt EOF loop)")
    parser.add_argument("--raw", action="store_true", help="Giữ nguyên mã màu ANSI")
    parser.add_argument("--step", action="append", default=[])
    parser.add_argument("cmd", nargs=argparse.REMAINDER)

    args = parser.parse_args()
    cmd = list(args.cmd)
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        sys.stderr.write("[PTY-ERROR] Thiếu lệnh cần chạy sau dấu --\n")
        return 2

    env = os.environ.copy()
    if args.unset_ci:
        env.pop("CI", None)
        env.pop("GITHUB_ACTIONS", None)
    if args.term == "UNSET":
        env.pop("TERM", None)
    elif args.term is not None:
        env["TERM"] = args.term
    else:
        env.setdefault("TERM", "xterm-256color")

    if args.stdin_eof:
        return run_stdin_eof_mode(cmd, env, args.timeout, args.max_bytes, args.raw)

    master_fd, slave_fd = pty.openpty()
    set_winsize(slave_fd, args.rows, args.cols)

    pid = os.fork()
    if pid == 0:
        try:
            os.setsid()
            fcntl.ioctl(slave_fd, termios.TIOCSCTTY, 0)
            os.dup2(slave_fd, 0)
            os.dup2(slave_fd, 1)
            os.dup2(slave_fd, 2)
            close_extra_fds()
            os.execvpe(cmd[0], cmd, env)
        except Exception as exc:
            os.write(2, f"[PTY-EXEC-ERROR] {exc}\n".encode("utf-8", errors="replace"))
            os._exit(127)

    os.close(slave_fd)
    decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
    all_chunks = []
    clean_buf = ""
    dsr_tail = b""
    cursor = 0
    total_bytes = 0
    child_exited = False
    exit_code = None
    global_deadline = time.monotonic() + args.timeout

    def check_child_exit() -> bool:
        nonlocal child_exited, exit_code
        if child_exited:
            return True
        try:
            wpid, status = os.waitpid(pid, os.WNOHANG)
            if wpid == pid:
                child_exited = True
                if os.WIFEXITED(status):
                    exit_code = os.WEXITSTATUS(status)
                elif os.WIFSIGNALED(status):
                    exit_code = 128 + os.WTERMSIG(status)
                else:
                    exit_code = 1
                return True
        except ChildProcessError:
            child_exited = True
            exit_code = exit_code if exit_code is not None else 0
            return True
        return False

    def pump(timeout: float) -> str:
        nonlocal clean_buf, total_bytes, dsr_tail
        if timeout < 0:
            timeout = 0
        try:
            rlist, _, _ = select.select([master_fd], [], [], timeout)
        except InterruptedError:
            return "timeout"
        if not rlist:
            return "timeout"
        try:
            data = os.read(master_fd, 4096)
        except OSError as exc:
            if exc.errno == errno.EIO:
                return "eof"
            raise
        if not data:
            return "eof"
        # Trả lời tự động ANSI DSR Cursor Position Query (\x1b[6n -> \x1b[1;1R) như terminal thật (cần cho fzf --height, v.v.)
        combined = dsr_tail + data
        dsr_count = combined.count(b"\x1b[6n")
        if dsr_count:
            for _ in range(dsr_count):
                try:
                    os.write(master_fd, b"\x1b[1;1R")
                except OSError:
                    break
        dsr_tail = combined[-3:]
        total_bytes += len(data)
        text = decoder.decode(data, final=False)
        all_chunks.append(text)
        clean_buf += strip_ansi(text)
        if total_bytes > args.max_bytes:
            return "loop"
        return "data"

    def emit_output() -> None:
        tail = decoder.decode(b"", final=True)
        if tail:
            all_chunks.append(tail)
        full = "".join(all_chunks)
        sys.stdout.write(full if args.raw else strip_ansi(full))
        sys.stdout.flush()

    def write_all(payload: bytes) -> None:
        view = memoryview(payload)
        sent = 0
        while sent < len(payload):
            try:
                n = os.write(master_fd, view[sent:])
                sent += n
            except OSError as exc:
                if exc.errno == errno.EIO:
                    return
                raise

    try:
        for raw_step in args.step:
            if time.monotonic() >= global_deadline:
                kill_pgroup(pid)
                emit_output()
                sys.stderr.write(f"[PTY-ERROR] GLOBAL_TIMEOUT ({args.timeout}s) before step: {raw_step}\n")
                return 124

            if raw_step.startswith("WAIT:"):
                body = raw_step[5:]
                step_timeout = 5.0
                parts = body.rsplit(":", 1)
                if len(parts) == 2:
                    try:
                        step_timeout = float(parts[1])
                        pattern_str = parts[0]
                    except ValueError:
                        pattern_str = body
                else:
                    pattern_str = body

                pattern = re.compile(pattern_str, re.IGNORECASE | re.MULTILINE)
                step_deadline = min(global_deadline, time.monotonic() + step_timeout)

                while True:
                    m = pattern.search(clean_buf, cursor)
                    if m:
                        cursor = m.end()
                        break
                    rem = step_deadline - time.monotonic()
                    if rem <= 0:
                        kill_pgroup(pid)
                        emit_output()
                        sys.stderr.write(
                            f"[PTY-ERROR] WAIT_TIMEOUT ({step_timeout}s) không khớp mẫu: {pattern_str}\n"
                        )
                        return 124
                    res = pump(min(rem, 0.1))
                    if res == "loop":
                        kill_pgroup(pid)
                        emit_output()
                        sys.stderr.write(
                            f"[PTY-ERROR] INFINITE_LOOP_DETECTED (>{args.max_bytes} bytes) ở bước WAIT:{pattern_str}\n"
                        )
                        return 125
                    if res == "eof":
                        check_child_exit()
                        m = pattern.search(clean_buf, cursor)
                        if m:
                            cursor = m.end()
                            break
                        emit_output()
                        sys.stderr.write(
                            f"[PTY-ERROR] EARLY_EOF (exit={exit_code}) khi đang chờ mẫu: {pattern_str}\n"
                        )
                        return 124

            elif raw_step.startswith("SENDLINE:"):
                cursor = len(clean_buf)
                write_all(decode_escapes(raw_step[9:]) + b"\n")

            elif raw_step.startswith("SEND:"):
                cursor = len(clean_buf)
                write_all(decode_escapes(raw_step[5:]))

            elif raw_step.startswith("SLEEP:"):
                dur = float(raw_step[6:])
                end_t = min(global_deadline, time.monotonic() + dur)
                while time.monotonic() < end_t:
                    res = pump(min(end_t - time.monotonic(), 0.1))
                    if res == "loop":
                        kill_pgroup(pid)
                        emit_output()
                        sys.stderr.write(f"[PTY-ERROR] INFINITE_LOOP_DETECTED (>{args.max_bytes} bytes)\n")
                        return 125
                    if res == "eof":
                        break

            elif raw_step == "CTRL_C":
                cursor = len(clean_buf)
                write_all(b"\x03")

            elif raw_step == "EOF":
                cursor = len(clean_buf)
                write_all(b"\x04")
                time.sleep(0.05)
                if not check_child_exit():
                    write_all(b"\x04")

            elif raw_step == "HUP":
                cursor = len(clean_buf)
                try:
                    os.killpg(pid, signal.SIGHUP)
                except OSError:
                    pass

            elif raw_step == "CHECK_NO_NESTED_BASH" or raw_step.startswith("CHECK_NO_NESTED_BASH:"):
                max_allowed = 0
                if ":" in raw_step:
                    try:
                        max_allowed = int(raw_step.split(":", 1)[1])
                        if max_allowed < 0:
                            raise ValueError("negative")
                    except ValueError:
                        kill_pgroup(pid)
                        sys.stderr.write(f"[PTY-ERROR] Tham số CHECK_NO_NESTED_BASH không hợp lệ: {raw_step}\n")
                        return 2
                nested = get_descendant_shells(pid)
                if len(nested) > max_allowed:
                    kill_pgroup(pid)
                    emit_output()
                    sys.stderr.write(
                        f"[PTY-ERROR] NESTED_SHELL_LEAK (thiếu exec?): root_pid={pid}, allowed={max_allowed}, found={len(nested)}, nested={nested}\n"
                    )
                    return 126

            else:
                kill_pgroup(pid)
                sys.stderr.write(f"[PTY-ERROR] Bước không hợp lệ: {raw_step}\n")
                return 2

        while True:
            rem = global_deadline - time.monotonic()
            if rem <= 0:
                kill_pgroup(pid)
                emit_output()
                sys.stderr.write(f"[PTY-ERROR] GLOBAL_TIMEOUT ({args.timeout}s) khi chờ tiến trình thoát\n")
                return 124
            res = pump(min(rem, 0.1))
            if res == "loop":
                kill_pgroup(pid)
                emit_output()
                sys.stderr.write(f"[PTY-ERROR] INFINITE_LOOP_DETECTED (>{args.max_bytes} bytes) sau bước cuối\n")
                return 125
            if res == "eof":
                break
            if check_child_exit():
                while pump(0.05) == "data":
                    pass
                break

        if not check_child_exit():
            wait_end = time.monotonic() + 1.0
            while time.monotonic() < wait_end and not check_child_exit():
                time.sleep(0.05)
        if not child_exited:
            kill_pgroup(pid)
            emit_output()
            sys.stderr.write("[PTY-ERROR] Tiến trình không thoát sau EOF PTY\n")
            return 124

        emit_output()
        return exit_code if exit_code is not None else 0
    finally:
        try:
            os.close(master_fd)
        except OSError:
            pass
        if not child_exited:
            kill_pgroup(pid)


if __name__ == "__main__":
    sys.exit(main())
