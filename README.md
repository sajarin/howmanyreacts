# howmanyreacts

Web app that measures npm package sizes in reacts.

One react = 2.9 KB (React's production brotli size).

## What it does

Enter a package name, get back how many reacts it costs. Helps you understand bundle impact before adding a dependency.

- Bundles with Rollup + esbuild
- Compresses with Brotli (level 11)
- Shows individual export sizes for tree-shakeable packages

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                        hmr-api (LFE)                        │
│  ┌──────────┐  ┌──────────┐  ┌────────────────────────────┐ │
│  │  Cowboy  │  │  Cache   │  │  camelcost port wrapper    │ │
│  │  HTTP    │  │  (ETS)   │  │  (gen_server)              │ │
│  └────┬─────┘  └────┬─────┘  └─────────────┬──────────────┘ │
│       │             │                      │                │
└───────┼─────────────┼──────────────────────┼────────────────┘
        │             │                      │ stdin/stdout
        │             │                      │ JSON
        │             │        ┌─────────────▼──────────────┐
        │             │        │      camelcost (Node.js)   │
        │             │        │  ┌────────────────────────┐│
        │             │        │  │ Rollup → esbuild → Br  ││
        │             │        │  └────────────────────────┘│
        │             │        └────────────────────────────┘
```

## Stack

- **Backend**: Erlang/OTP with LFE (Lisp Flavored Erlang), Cowboy HTTP, ETS cache
- **Analysis**: [camelcost](https://github.com/sajarin/camelcost), vendored as a git submodule at `camelcost/` and driven over an Erlang port (stdin/stdout JSON)
- **Frontend**: Vanilla JS, single HTML file in `priv/static/`

## Run locally

```bash
git submodule update --init
(cd camelcost && bun install)
rebar3 lfe compile
rebar3 shell
```

Server starts on port 3005.

## API

### GET /api/analyze/:package

Analyze a package and return size information.

```json
{
  "package": "date-fns",
  "version": "4.1.0",
  "size": 16100,
  "raw": 73000,
  "exports": 250,
  "exportSizes": [
    {"name": "addSeconds", "size": 171},
    {"name": "addDays", "size": 195}
  ],
  "treeShakeable": true
}
```

### GET /api/suggest/:prefix

Autocomplete from the precomputed package index (`priv/suggestions.json`).

### GET /health

Health check endpoint.

## Deploy

Fly.io, built from the `Dockerfile` in this repo. The submodule must be checked out first.

```bash
git submodule update --init
fly deploy
```

## License

MIT
