"""Validate the MCP server config against the Pydantic schema.

The schema is the only data validation. The Go loader trusts this result and
fails loudly on I/O errors instead of re-validating the fields.
"""

import os
from typing import Literal
from urllib.parse import urlparse

import yaml
from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
    model_validator,
)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MCP_CONFIGS = (os.path.join(ROOT, "k8s", "base", "mcp", "servers.yaml"),)

NAME = r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"
TOKEN = r"^[A-Z_][A-Z0-9_]*$"


class Server(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    name: str = Field(pattern=NAME)
    url: str
    transport: Literal["streamable-http", "sse"] = "streamable-http"
    token_env: str | None = Field(default=None, pattern=TOKEN)
    auth: Literal["bearer", "raw"] = "bearer"
    timeout_seconds: int = Field(default=120, ge=1, le=3600)

    @field_validator("url")
    @classmethod
    def absolute_http_url(cls, value: str) -> str:
        parsed = urlparse(value)
        if parsed.scheme not in ("http", "https") or not parsed.hostname:
            raise ValueError("must be an absolute http(s) URL with a host")
        return value


class Config(BaseModel):
    model_config = ConfigDict(extra="forbid")

    servers: list[Server] = Field(default_factory=list)

    @model_validator(mode="after")
    def unique_names(self):
        names = [server.name for server in self.servers]
        duplicates = sorted({name for name in names if names.count(name) > 1})
        if duplicates:
            raise ValueError(f"duplicate server names: {', '.join(duplicates)}")
        return self


def load_config(path: str) -> Config:
    with open(path, encoding="utf-8") as handle:
        raw = yaml.safe_load(handle)
    return Config.model_validate(raw)


def test_mcp_schema() -> None:
    for config_path in MCP_CONFIGS:
        load_config(config_path)
