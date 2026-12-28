from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

Kind = Literal["monte_carlo_pi", "image_resize", "csv_aggregate"]


class Params(BaseModel):
    model_config = ConfigDict(extra="forbid")
    samples: int = Field(5000000, ge=1, le=50000000)
    seed: int | None = Field(None, ge=0)
    extra_ms: int = Field(0, ge=0, le=15000)
    fail: bool = False
    input_key: str = Field("sample.jpg", max_length=512, min_length=1)
    sizes: list[Annotated[int, Field(ge=1, le=4096)]] = Field(
        [1280, 640, 320], min_length=1, max_length=8
    )
    watermark: str = Field("ComputeFabric", max_length=100)
    rows: int = Field(200000, ge=1, le=500000)


class Task(BaseModel):
    type: Kind
    params: Params = Field(default_factory=Params)


class Batch(BaseModel):
    count: int = Field(ge=1, le=2000)
    mix: bool = False
    type: Kind | None = None
    params: Params = Field(default_factory=Params)

    @model_validator(mode="after")
    def check_mode(self):
        if self.mix == (self.type is not None):
            raise ValueError("Specify either mix=true or type")
        return self


def lane(kind, p):
    return (
        "fast"
        if kind == "monte_carlo_pi" and p.get("samples", 5000000) <= 1000000
        else "standard"
    )
