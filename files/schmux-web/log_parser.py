import os
import re
import gzip
from dataclasses import dataclass, field


@dataclass
class Session:
    session_name: str       # "ssh-20260517-143215-12345-work"  <- primary ID
    date: str               # "2026-05-17"
    label: str              # user label or ""
    ip: str                 # SSH client IP
    time_str: str           # "14:32:15" for display
    ssh_log_path: str
    pane_log_paths: list = field(default_factory=list)
    proctree_path: str | None = None


@dataclass
class SearchHit:
    session_name: str
    filename: str
    line_number: int
    line_text: str


_SESSION_NAME_RE = re.compile(r"^ssh-(\d{4})(\d{2})(\d{2})-(\d{6})-(\d+)(?:-(.*))?$")
_DATE_DIR_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def _session_date(session_name: str) -> str:
    m = _SESSION_NAME_RE.match(session_name)
    if not m:
        raise ValueError(f"Cannot parse date from session name: {session_name!r}")
    return f"{m.group(1)}-{m.group(2)}-{m.group(3)}"


def _session_hhmmss(session_name: str) -> str:
    m = _SESSION_NAME_RE.match(session_name)
    if not m:
        raise ValueError(f"Cannot parse time from session name: {session_name!r}")
    return m.group(4)


def detect_log_type(filename: str) -> str:
    base = filename[:-3] if filename.endswith(".gz") else filename
    if "-pane-" in base:
        return "pane"
    if base.endswith(".ssh.log"):
        return "ssh"
    if base.endswith(".proctree.log"):
        return "proctree"
    return "other"


def read_log_file(path: str) -> str:
    if path.endswith(".gz"):
        with gzip.open(path, "rt", encoding="utf-8", errors="replace") as f:
            return f.read()
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        return f.read()


def parse_ssh_log(path: str) -> dict:
    try:
        content = read_log_file(path)
    except OSError:
        return {}
    result = {"session_name": "", "label": "", "ip": "", "action": ""}
    for line in content.splitlines():
        if line.startswith("ssh_client="):
            result["ip"] = line.split("=", 1)[1].split()[0]
        elif line.startswith("tmux_action="):
            action = line.split("=", 1)[1]
            result["action"] = action
            # "new session=ssh-20260517-143215-12345-work at ..."
            m = re.search(r"session=(ssh-\S+)", action)
            if m:
                result["session_name"] = m.group(1)
                name_m = _SESSION_NAME_RE.match(m.group(1))
                if name_m and name_m.group(6):
                    result["label"] = name_m.group(6)
    return result


def _build_session_from_ssh_log(ssh_log_path: str, date: str, date_dir: str) -> Session | None:
    parsed = parse_ssh_log(ssh_log_path)
    if not parsed.get("session_name"):
        return None

    session_name = parsed["session_name"]
    try:
        hhmmss = _session_hhmmss(session_name)
    except ValueError:
        return None

    time_str = f"{hhmmss[:2]}:{hhmmss[2:4]}:{hhmmss[4:6]}"

    pane_log_paths = []
    proctree_path = None
    try:
        for fname in sorted(os.listdir(date_dir)):
            if not fname.startswith(hhmmss):
                continue
            fpath = os.path.join(date_dir, fname)
            if not os.path.isfile(fpath):
                continue
            log_type = detect_log_type(fname)
            if log_type == "pane":
                pane_log_paths.append(fpath)
            elif log_type == "proctree":
                proctree_path = fpath
    except OSError:
        pass

    return Session(
        session_name=session_name,
        date=date,
        label=parsed.get("label", ""),
        ip=parsed.get("ip", ""),
        time_str=time_str,
        ssh_log_path=ssh_log_path,
        pane_log_paths=pane_log_paths,
        proctree_path=proctree_path,
    )


def list_sessions(log_root: str) -> list[Session]:
    if not os.path.isdir(log_root):
        return []

    date_dirs = sorted(
        (d for d in os.listdir(log_root) if _DATE_DIR_RE.match(d)),
        reverse=True,
    )

    sessions = []
    for date in date_dirs:
        date_dir = os.path.join(log_root, date)
        if not os.path.isdir(date_dir):
            continue
        for fname in sorted(os.listdir(date_dir)):
            if detect_log_type(fname) != "ssh":
                continue
            ssh_log_path = os.path.join(date_dir, fname)
            session = _build_session_from_ssh_log(ssh_log_path, date, date_dir)
            if session:
                sessions.append(session)

    return sessions


def get_session(log_root: str, session_name: str) -> Session | None:
    try:
        date = _session_date(session_name)
    except ValueError:
        return None

    date_dir = os.path.join(log_root, date)
    if not os.path.isdir(date_dir):
        return None

    try:
        hhmmss = _session_hhmmss(session_name)
    except ValueError:
        return None

    for fname in os.listdir(date_dir):
        if detect_log_type(fname) != "ssh":
            continue
        if not fname.startswith(hhmmss):
            continue
        ssh_log_path = os.path.join(date_dir, fname)
        session = _build_session_from_ssh_log(ssh_log_path, date, date_dir)
        if session and session.session_name == session_name:
            return session

    return None


def parse_proctree(content: str) -> list[dict]:
    snapshots = []
    session_meta: list[str] = []
    current_header: str | None = None
    current_lines: list[str] = []
    in_session = False

    for line in content.splitlines():
        if line.startswith("=== proctree start"):
            in_session = True
            session_meta = [line]
        elif line.startswith("=== proctree end"):
            if current_header and current_lines:
                snapshots.append({"header": current_header, "lines": current_lines})
            in_session = False
        elif re.match(r"^--- \d{4}-\d{2}-\d{2}", line):
            if current_header and current_lines:
                snapshots.append({"header": current_header, "lines": current_lines})
            current_header = line
            current_lines = []
        elif in_session:
            if current_header is not None:
                current_lines.append(line)
            else:
                session_meta.append(line)

    if current_header and current_lines:
        snapshots.append({"header": current_header, "lines": current_lines})

    return snapshots


def search_logs(log_root: str, pattern: str, max_results: int = 500) -> list[SearchHit]:
    from ansi_renderer import strip_ansi

    try:
        regex = re.compile(pattern, re.IGNORECASE)
    except re.error:
        regex = re.compile(re.escape(pattern), re.IGNORECASE)

    results: list[SearchHit] = []
    for session in list_sessions(log_root):
        log_paths = session.pane_log_paths[:]
        if session.proctree_path:
            log_paths.append(session.proctree_path)
        log_paths.append(session.ssh_log_path)

        for path in log_paths:
            try:
                content = read_log_file(path)
            except OSError:
                continue
            filename = os.path.basename(path)
            for lineno, line in enumerate(content.splitlines(), 1):
                plain = strip_ansi(line)
                if regex.search(plain):
                    results.append(SearchHit(
                        session_name=session.session_name,
                        filename=filename,
                        line_number=lineno,
                        line_text=plain,
                    ))
                    if len(results) >= max_results:
                        return results

    return results
