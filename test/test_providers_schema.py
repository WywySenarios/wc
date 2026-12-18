"""Validate the encrypted LLM providers file structure.

Provider fields are SOPS-encrypted, so the schema checks the document structure
and that each field has the SOPS `ENC[...]` envelope.
"""

import os

import yaml
from pydantic import BaseModel, ConfigDict, Field

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROVIDERS_CONFIG = os.path.join(ROOT, "k8s", "base", "providers", "providers.sops.yaml")

ENCRYPTED = r"^ENC\[[^\]\r\n]+\]$"


class Provider(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(pattern=ENCRYPTED)
    base_url: str = Field(pattern=ENCRYPTED)
    api_key: str = Field(pattern=ENCRYPTED)


class Sops(BaseModel):
    model_config = ConfigDict(extra="allow")

    version: str = Field(min_length=1)


class ProvidersFile(BaseModel):
    model_config = ConfigDict(extra="forbid")

    sops: Sops
    providers: list[Provider] = Field(min_length=1)


def load_providers() -> ProvidersFile:
    with open(PROVIDERS_CONFIG, encoding="utf-8") as handle:
        raw = yaml.safe_load(handle)
    return ProvidersFile.model_validate(raw)


def test_providers_schema() -> None:
    load_providers()
