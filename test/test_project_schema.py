"""Validate the project roster against the Pydantic schema.

The schema is the only data validation. The Go and TypeScript readers trust this
result and fail loudly on I/O errors instead of re-validating the fields.
"""

import os

import yaml
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECTS_DIR = os.path.join(ROOT, "k8s", "base", "projects")

NAME = r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"


class Project(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    name: str = Field(pattern=NAME)
    description: str | None = Field(default=None, min_length=1)
    root: str = Field(min_length=1)

    @field_validator("root")
    @classmethod
    def absolute_clean_root(cls, value: str) -> str:
        if (
            "\x00" in value
            or not os.path.isabs(value)
            or os.path.normpath(value) != value
        ):
            raise ValueError(f"root {value!r} must be an absolute clean path")
        return value


class Roster(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    projects: list[Project] = Field(min_length=1)

    @model_validator(mode="after")
    def unique_names(self):
        names = [project.name for project in self.projects]
        duplicates = sorted({name for name in names if names.count(name) > 1})
        if duplicates:
            raise ValueError(f"duplicate project names: {', '.join(duplicates)}")
        return self


def load_roster() -> Roster:
    roster_path = os.path.join(PROJECTS_DIR, "projects.yaml")
    with open(roster_path, encoding="utf-8") as handle:
        raw = yaml.safe_load(handle)
    return Roster.model_validate(raw)


def test_project_schema() -> None:
    load_roster()
