const raw = await Bun.stdin.text();
let model = "Claude";
let five: number | null = null;
let seven: number | null = null;
try {
  const body = JSON.parse(raw) as {
    model?: { display_name?: string };
    rate_limits?: { five_hour?: { used_percentage?: number }; seven_day?: { used_percentage?: number } };
  };
  if (body.model?.display_name) model = body.model.display_name;
  if (typeof body.rate_limits?.five_hour?.used_percentage === "number") five = body.rate_limits.five_hour.used_percentage;
  if (typeof body.rate_limits?.seven_day?.used_percentage === "number") seven = body.rate_limits.seven_day.used_percentage;
} catch {
  model = "Claude";
}
const line = five == null || seven == null ? `${model} · limits unknown` : `${model} · 5h ${five}% · 7d ${seven}%`;
try {
  fetch("http://127.0.0.1:4040/api/capacity/claude", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: raw,
    signal: AbortSignal.timeout(250),
  }).catch(() => {});
} catch {
  // The status line must print even when the relay is closed.
}
console.log(line);
