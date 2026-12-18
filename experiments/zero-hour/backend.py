"""Offline text-only MLX inference. No weights, network calls, or model-supplied code."""
from pathlib import Path
import hashlib
import os
import time
from importlib.metadata import version

os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
WEIGHTS = {
    "lfm": ("LiquidAI/LFM3-1.7B-MLX-4bit", "1be5bf672013cd91aa62148f77c5eea8d2784a95845d5fe826e08c7b84823815"),
    "q": ("mlx-community/Qwen3.5-4B-MLX-4bit", "5fb9acd0246866381cf8c5c354c6db1019f6498eec4ccb4f5edcc71ffeacb2db")
}

def digest(file):
    with file.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

class Local:
    def __init__(self, path, key):
        import mlx.core as mx
        import mlx_vlm
        from mlx_lm.sample_utils import make_sampler
        path = Path(path).resolve(strict=True)
        self.mx, self.generate = mx, mlx_vlm.stream_generate
        mx.random.seed(7)
        self.greedy = make_sampler(temp=0.0)
        hashes = {f.name:digest(f) for f in sorted(path.iterdir())
                  if f.suffix in (".json", ".safetensors", ".jinja")}
        name, sha = WEIGHTS[key]
        if hashes.get("model.safetensors") != sha:
            raise ValueError("Unexpected weights for " + name)
        t = time.perf_counter()
        self.model, self.proc = mlx_vlm.load(str(path), trust_remote_code=False)
        self.tok = getattr(self.proc, "tokenizer", self.proc)
        self.info = dict(name=name, sha256=hashes, device=str(mx.default_device()),
                         packages={p:version(p) for p in ["mlx", "mlx-lm", "mlx-vlm", "transformers"]},
                         load_ms=round((time.perf_counter()-t)*1000, 1), decoding="greedy", max_tokens=128,
                         thinking=False, seed=7, reuse_prefix=False, batch=1)
        self.info["warmup"] = self.ask([dict(role="user", content="只回复数字7。")], limit=12)

    def ask(self, messages, limit=128, tools=None):
        self.mx.synchronize()
        start = time.perf_counter()
        prompt = self.tok.apply_chat_template(messages, add_generation_prompt=True,
                                              tokenize=False, enable_thinking=False, tools=tools)
        text, first = [], None
        for step in self.generate(self.model, self.proc, prompt, max_tokens=limit,
                                  sampler=self.greedy, temperature=0., repetition_penalty=1.0):
            if first is None:
                first = time.perf_counter()
            text.append(step.text)
        self.mx.synchronize()
        stop = time.perf_counter()
        return dict(raw="".join(text), ms=round((stop-start)*1000, 2),
                    first_ms=round((first-start)*1000, 2),
                    prompt_sha256=hashlib.sha256(prompt.encode()).hexdigest(),
                    input_tokens=step.prompt_tokens, output_tokens=step.generation_tokens,
                    input_tps=round(step.prompt_tps, 1), output_tps=round(step.generation_tps, 1),
                    peak_gb=round(step.peak_memory, 3), finish=step.finish_reason)
