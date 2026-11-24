# Plans file

Copy this shape to `~/.narada/plans.toml` yourself. Narada does not write that file.

```toml
[claude-code]
plan = "pro"
windowHours = 5
capability = "heavy"
strengths = ["reasoning", "review", "design", "specs"]

[grok]
plan = "basic"
windowHours = 24
capability = "standard"
strengths = ["implementation"]

[antigravity]
plan = "free"
windowHours = 24
capability = "standard"
strengths = ["design polish", "broad passes", "light work"]
```

An allowance is optional. Without `allowanceTokens`, Grok and Antigravity stay unknown.
The note is `Add your plan to ~/.narada/plans.toml`. A present allowance is an estimate,
not a live meter.
