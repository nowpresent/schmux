#!/usr/bin/env python3
import argparse
import os
import sys


def create_app(config: dict):
    from fastapi import FastAPI
    from fastapi.templating import Jinja2Templates
    from web_app import router

    app = FastAPI(title="schmux-web")
    app.state.log_root = config["log_root"]
    app.state.agentboard_port = config["agentboard_port"]

    templates_dir = os.path.join(os.path.dirname(__file__), "templates")
    app.state.templates = Jinja2Templates(directory=templates_dir)

    app.include_router(router)
    return app


def main():
    parser = argparse.ArgumentParser(
        description="schmux-web: web log browser for schmux tmux session logs"
    )
    parser.add_argument(
        "--log-dir",
        default=os.path.expanduser("~/.local/var/log/schmux"),
        help="path to schmux log root (default: ~/.local/var/log/schmux)",
    )
    parser.add_argument(
        "--host",
        default="127.0.0.1",
        help="bind host (default: 127.0.0.1)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=8765,
        help="bind port (default: 8765)",
    )
    parser.add_argument(
        "--agentboard-port",
        type=int,
        default=3000,
        dest="agentboard_port",
        help="agentboard port for homepage link (default: 3000)",
    )
    parser.add_argument(
        "--debug",
        action="store_true",
        help="enable debug/reload mode",
    )
    args = parser.parse_args()

    config = {
        "log_root": args.log_dir,
        "agentboard_port": args.agentboard_port,
    }
    app = create_app(config)

    import uvicorn
    uvicorn.run(
        app,
        host=args.host,
        port=args.port,
        log_level="debug" if args.debug else "info",
    )


if __name__ == "__main__":
    main()
