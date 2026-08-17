# Market Watch for Omarchy

Local Omarchy 4 plugin showing configurable stock and forex charts.

Supported timeframes include 1m, 5m, 15m, 30m, 60m, 90m, 1d, and 1wk.

The default Yahoo Finance chart endpoint does not require an API key. The
manifest nevertheless supports `none`, `inline`, `file`, and `env` key sources
for a compatible proxy or alternate endpoint. A custom endpoint can use
`{symbol}` and `{key}` placeholders.

Yahoo symbols include `AAPL`, `MSFT`, `EURUSD=X`, and `GBPUSD=X`.

This is a display-only market monitor, not investment advice. Yahoo's terms,
data delays, rate limits, and exchange licensing apply.
