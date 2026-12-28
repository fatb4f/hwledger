"""Strict Pydantic v2 wire model base class and canonical JSON serializer for hwledger."""

from __future__ import annotations

import json
from typing import Any

from pydantic import BaseModel, ConfigDict


class StrictWireModel(BaseModel):
    """Fail-closed Pydantic v2 wire base model aligned with CUE Tier-1 closed structs.

    - `extra="forbid"` rejects undeclared fields identically to CUE `close({...})`.
    - `allow_inf_nan=False` rejects IEEE-754 `NaN` / `±Infinity` not representable in JSON/CUE.
    - `frozen=True` prevents post-validation mutation of evaluated CBF records.
    """

    model_config = ConfigDict(
        extra="forbid",
        allow_inf_nan=False,
        frozen=True,
    )


def canonical_wire_json(model: BaseModel) -> str:
    """Serialize a validated wire model to canonical JSON for CUE Tier-1 re-vetting.

    Always uses `exclude_none=True` (never `exclude_defaults=True`, which would drop
    explicit false/zero booleans and counters), `sort_keys=True`, and `allow_nan=False`.
    """
    payload: Any = model.model_dump(mode="json", exclude_none=True)
    return json.dumps(payload, sort_keys=True, separators=(",", ":"), allow_nan=False)
