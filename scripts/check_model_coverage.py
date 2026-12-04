"""Fail when a dbt model is missing documentation or a primary-key test.

Rules, for every model under transform/models:

1. The model has exactly one YAML entry, and every YAML entry has a .sql file.
2. The model and each of its listed columns have a non-empty description.
3. The model has a primary-key test: a column tested both `not_null` and
   `unique`, or a model-level `unique_combination_of_columns` test.

It reads only the project files, so it runs in pre-commit and CI without a
warehouse connection. That the listed columns match the built tables is
enforced by the contracts on the marts.

Usage:
    python scripts/check_model_coverage.py
"""

from __future__ import annotations

import sys
from pathlib import Path

import yaml

MODELS_DIR = Path(__file__).resolve().parents[1] / "transform" / "models"


def test_names(tests: list | None) -> set[str]:
    """Names of the tests in a `data_tests` list (plain strings or one-key dicts)."""
    names = set()
    for test in tests or []:
        names.add(test if isinstance(test, str) else next(iter(test)))
    return names


def load_yaml_models() -> tuple[dict[str, dict], list[str]]:
    """Every model entry in the project's YAML files, by name, plus duplicate errors."""
    models: dict[str, dict] = {}
    errors = []
    for path in sorted(MODELS_DIR.rglob("*.yml")):
        content = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
        for model in content.get("models") or []:
            name = model["name"]
            if name in models:
                errors.append(f"{name}: documented in more than one YAML file")
            models[name] = model
    return models, errors


def check_files(yaml_models: dict[str, dict]) -> list[str]:
    errors = []
    sql_models = {path.stem for path in MODELS_DIR.rglob("*.sql")}

    for name in sorted(sql_models - yaml_models.keys()):
        errors.append(f"{name}: no YAML entry")
    for name in sorted(yaml_models.keys() - sql_models):
        errors.append(f"{name}: YAML entry without a .sql file")

    for name in sorted(sql_models & yaml_models.keys()):
        model = yaml_models[name]
        if not str(model.get("description") or "").strip():
            errors.append(f"{name}: no model description")

        has_key_test = "unique_combination_of_columns" in test_names(model.get("data_tests"))
        for column in model.get("columns") or []:
            if not str(column.get("description") or "").strip():
                errors.append(f"{name}.{column['name']}: no column description")
            if {"not_null", "unique"} <= test_names(column.get("data_tests")):
                has_key_test = True
        if not has_key_test:
            errors.append(f"{name}: no primary-key test (not_null + unique, or a combination)")

    return errors


def main() -> int:
    yaml_models, errors = load_yaml_models()
    errors += check_files(yaml_models)
    for error in errors:
        print(error)
    print(f"{len(yaml_models)} models checked: {len(errors)} problems")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
