"""Journalisation : chaque événement (entrée, sortie, raison, PnL, frais, slippage, blocage de risque) en JSON lines."""
import json
import logging
from pathlib import Path

log = logging.getLogger("trading")


class Journal:
    def __init__(self, path: str | None = None, echo: bool = True):
        self.path = Path(path) if path else None
        self.echo = echo
        self.events: list[dict] = []
        if self.path:
            self.path.parent.mkdir(parents=True, exist_ok=True)

    def __call__(self, event: dict) -> None:
        self.events.append(event)
        if self.path:
            with self.path.open("a", encoding="utf-8") as f:
                f.write(json.dumps(event, default=str, ensure_ascii=False) + "\n")
        if self.echo:
            log.info("%s", json.dumps(event, default=str, ensure_ascii=False))
