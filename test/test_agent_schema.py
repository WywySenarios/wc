"""Validate the agent roster against the Pydantic schema.

The schema is the only data validation. The Go and TypeScript readers trust this
result and fail loudly on I/O errors instead of re-validating the fields.
"""

import os
import re

import yaml
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AGENTS_DIR = os.path.join(ROOT, "k8s", "base", "agents")

NAME = r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"
PROMPT_FILE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9._-]*\.md$")


class Agent(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    name: str = Field(pattern=NAME)
    description: str = Field(min_length=1)
    subagent: bool
    primary: bool
    prompt: list[str] = Field(min_length=1)

    @field_validator("prompt")
    @classmethod
    def flat_prompt_files(cls, value: list[str]) -> list[str]:
        for name in value:
            if os.path.basename(name) != name or not PROMPT_FILE.fullmatch(name):
                raise ValueError(f"prompt file {name!r} must be a flat .md filename")
        return value


class Roster(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    agents: list[Agent] = Field(min_length=1)

    @model_validator(mode="after")
    def unique_names(self):
        names = [agent.name for agent in self.agents]
        duplicates = sorted({name for name in names if names.count(name) > 1})
        if duplicates:
            raise ValueError(f"duplicate agent names: {', '.join(duplicates)}")
        return self


def load_roster() -> Roster:
    roster_path = os.path.join(AGENTS_DIR, "agents.yaml")
    with open(roster_path, encoding="utf-8") as handle:
        raw = yaml.safe_load(handle)
    return Roster.model_validate(raw)


def test_agent_schema() -> None:
    roster = load_roster()

    errors = []
    referenced = set()
    for agent in roster.agents:
        for prompt_name in agent.prompt:
            referenced.add(prompt_name)
            prompt_path = os.path.join(AGENTS_DIR, prompt_name)
            if not os.path.isfile(prompt_path):
                errors.append(f"{agent.name}: prompt {prompt_name!r} does not exist")
                continue
            try:
                with open(prompt_path, encoding="utf-8") as handle:
                    if not handle.read().strip():
                        errors.append(f"{agent.name}: prompt {prompt_name!r} is empty")
            except OSError as err:
                errors.append(
                    f"{agent.name}: prompt {prompt_name!r} cannot be read: {err}"
                )

    for name in sorted(os.listdir(AGENTS_DIR)):
        if name.endswith(".md") and name not in referenced:
            errors.append(f"orphan prompt {name!r} is not referenced by agents.yaml")

    assert not errors, "\n".join(errors)
