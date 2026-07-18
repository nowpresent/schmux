import re
import html

ANSI2HTML_AVAILABLE = False
_converter = None

try:
    from ansi2html import Ansi2HTMLConverter
    _converter = Ansi2HTMLConverter(inline=True)
    ANSI2HTML_AVAILABLE = True
except ImportError:
    pass

_ANSI_ESCAPE = re.compile(
    r"\x1B\[[0-9;?]*[ -/]*[@-~]"
    r"|\x1B[@-Z\\-_]"
    r"|\x1B\][^\x07]*(?:\x07|\x1B\\)"
)


def strip_ansi(text: str) -> str:
    return _ANSI_ESCAPE.sub("", text)


def render_ansi(text: str) -> tuple[str, bool]:
    if ANSI2HTML_AVAILABLE and _converter is not None:
        try:
            fragment = _converter.convert(text, full=False)
            return fragment, True
        except Exception:
            pass
    return "<pre>" + html.escape(strip_ansi(text)) + "</pre>", False
