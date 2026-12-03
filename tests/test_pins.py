"""uvx and the Docker image install from different files; both must stay frozen."""

import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _normalise(requirement: str) -> str:
    return "".join(requirement.split())


def test_every_runtime_dependency_is_an_exact_pin():
    project = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]
    loose = [dep for dep in project["dependencies"] if "==" not in dep]
    assert loose == []


def test_every_build_dependency_is_an_exact_pin():
    build = tomllib.loads((ROOT / "pyproject.toml").read_text())["build-system"]
    loose = [dep for dep in build["requires"] if "==" not in dep]
    assert loose == []


def test_requirements_lock_matches_pyproject_pins():
    project = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]
    locked = [
        line
        for line in (ROOT / "requirements.lock").read_text().splitlines()
        if line.strip() and not line.startswith("#")
    ]
    assert sorted(map(_normalise, locked)) == sorted(map(_normalise, project["dependencies"]))


def test_python_version_is_bounded():
    project = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]
    assert project["requires-python"] == "==3.12.*"


def test_every_uvx_command_names_the_python_version():
    # A URL install ignores requires-python when uvx picks the interpreter.
    for name in ("README.md", "install.ps1"):
        lines = (ROOT / name).read_text().splitlines()
        missing = [line for line in lines if "--from" in line and "--python" not in line]
        assert missing == [], name
