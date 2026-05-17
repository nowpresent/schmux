import re
import html
import os
import socket

from fastapi import APIRouter, Request, HTTPException
from fastapi.responses import PlainTextResponse

import log_parser
import ansi_renderer

router = APIRouter()

_SESSION_NAME_RE = re.compile(r"^ssh-\d{8}-\d{6}-\d+[\w-]*$")
_SAFE_FILENAME_RE = re.compile(r"^[^/\\]+$")


def _safe_session_name(name: str) -> bool:
    return bool(_SESSION_NAME_RE.match(name)) and ".." not in name


def _safe_filename(name: str) -> bool:
    return bool(_SAFE_FILENAME_RE.match(name)) and ".." not in name


def _agentboard_url(request: Request) -> str | None:
    port = request.app.state.agentboard_port
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=1):
            return f"http://localhost:{port}"
    except OSError:
        return None


def _highlight(text: str, pattern: str) -> str:
    escaped = html.escape(text)
    try:
        return re.sub(
            f"({re.escape(pattern)})",
            r"<mark>\1</mark>",
            escaped,
            flags=re.IGNORECASE,
        )
    except re.error:
        return escaped


@router.get("/")
async def index(request: Request):
    log_root = request.app.state.log_root
    sessions = log_parser.list_sessions(log_root)
    agentboard_url = _agentboard_url(request)
    return request.app.state.templates.TemplateResponse(
        "index.html",
        {"request": request, "sessions": sessions, "agentboard_url": agentboard_url},
    )


@router.get("/session/{session_name:path}")
async def view_session(request: Request, session_name: str):
    if not _safe_session_name(session_name):
        raise HTTPException(status_code=400, detail="Invalid session name")
    log_root = request.app.state.log_root
    session = log_parser.get_session(log_root, session_name)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    return request.app.state.templates.TemplateResponse(
        "session.html",
        {"request": request, "session": session},
    )


@router.get("/log/{session_name:path}/{filename}")
async def view_log(request: Request, session_name: str, filename: str):
    if not _safe_session_name(session_name) or not _safe_filename(filename):
        raise HTTPException(status_code=400, detail="Invalid parameters")
    log_root = request.app.state.log_root
    try:
        date = log_parser._session_date(session_name)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid session name")
    path = os.path.join(log_root, date, filename)
    if not os.path.isfile(path):
        raise HTTPException(status_code=404, detail="Log file not found")
    try:
        content = log_parser.read_log_file(path)
    except OSError:
        raise HTTPException(status_code=500, detail="Failed to read log file")

    log_type = log_parser.detect_log_type(filename)
    templates = request.app.state.templates
    ctx = {"request": request, "session_name": session_name, "filename": filename}

    if log_type == "pane":
        rendered, used_ansi2html = ansi_renderer.render_ansi(content)
        return templates.TemplateResponse(
            "pane_log.html",
            {**ctx, "content": rendered, "used_ansi2html": used_ansi2html},
        )
    if log_type == "ssh":
        return templates.TemplateResponse("ssh_log.html", {**ctx, "content": content})
    if log_type == "proctree":
        snapshots = log_parser.parse_proctree(content)
        return templates.TemplateResponse(
            "proctree_log.html", {**ctx, "snapshots": snapshots}
        )
    return templates.TemplateResponse(
        "pane_log.html",
        {**ctx, "content": "<pre>" + html.escape(content) + "</pre>", "used_ansi2html": False},
    )


@router.get("/raw/{session_name:path}/{filename}")
async def raw_log(request: Request, session_name: str, filename: str):
    if not _safe_session_name(session_name) or not _safe_filename(filename):
        raise HTTPException(status_code=400, detail="Invalid parameters")
    log_root = request.app.state.log_root
    try:
        date = log_parser._session_date(session_name)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid session name")
    path = os.path.join(log_root, date, filename)
    if not os.path.isfile(path):
        raise HTTPException(status_code=404, detail="Log file not found")
    try:
        content = log_parser.read_log_file(path)
    except OSError:
        raise HTTPException(status_code=500, detail="Failed to read log file")
    return PlainTextResponse(content)


@router.get("/search")
async def search(request: Request, q: str = ""):
    q = q.strip()
    hits: list[log_parser.SearchHit] = []
    truncated = False
    if q:
        log_root = request.app.state.log_root
        hits = log_parser.search_logs(log_root, q)
        truncated = len(hits) >= 500

    grouped: dict[str, list[log_parser.SearchHit]] = {}
    for hit in hits:
        grouped.setdefault(hit.session_name, []).append(hit)

    return request.app.state.templates.TemplateResponse(
        "search.html",
        {
            "request": request,
            "q": q,
            "grouped": grouped,
            "total": len(hits),
            "truncated": truncated,
            "highlight": _highlight,
        },
    )
