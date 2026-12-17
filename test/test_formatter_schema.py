"""Validate the formatter config against the schema.

The schema is the only data validation. The Go formatter loader trusts this
result and fails loudly on I/O errors instead of re-validating the fields.
"""

import os
from typing import Annotated

import yaml
from pydantic import BaseModel, ConfigDict, Field

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG_PATH = os.path.join(ROOT, "k8s", "base", "formatters", "config.yaml")


_GLOB_ESCAPED = r"\\[^/]"
_GLOB_CHAR = r"[^\\\[/]"
_GLOB_CLASS_CHAR = r"[^\\\]/-]"
_GLOB_ELEMENT = rf"(?:{_GLOB_ESCAPED}|{_GLOB_CLASS_CHAR})"
_GLOB_ELEMENTS = rf"(?:{_GLOB_ELEMENT}(?:-{_GLOB_ELEMENT})?)*"
_GLOB_FIRST_ELEMENT = rf"(?:{_GLOB_ESCAPED}|[^\\\]\-\^/])"
_GLOB_CLASS = (
    rf"\[(?:\^{_GLOB_ELEMENT}(?:-{_GLOB_ELEMENT})?{_GLOB_ELEMENTS}"
    rf"|{_GLOB_FIRST_ELEMENT}(?:-{_GLOB_ELEMENT})?{_GLOB_ELEMENTS})\]"
)
_GLOB_TOKEN = rf"(?:{_GLOB_CHAR}|{_GLOB_ESCAPED}|{_GLOB_CLASS})"
_GLOB_PATTERN = rf"\A(?:{_GLOB_TOKEN})+\z"


class Rule(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    name: str = Field(min_length=1)
    match: list[Annotated[str, Field(pattern=_GLOB_PATTERN)]] = Field(min_length=1)
    command: list[Annotated[str, Field(min_length=1)]] = Field(min_length=1)


class Config(BaseModel):
    model_config = ConfigDict(extra="forbid")

    timeout_seconds: int = Field(ge=1)
    formatters: list[Rule] = Field(default_factory=list)


def load_config(path: str) -> Config:
    with open(path, encoding="utf-8") as handle:
        raw = yaml.safe_load(handle)
    return Config.model_validate(raw)


def test_formatter_schema() -> None:
    load_config(CONFIG_PATH)
