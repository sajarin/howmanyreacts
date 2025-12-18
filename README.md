# howmanyreacts

Web app that measures npm package sizes in reacts.

One react = 2.9 KB (React's production brotli size).

## What it does

Enter a package name, get back how many reacts it costs. Helps you understand bundle impact before adding a dependency.

- Bundles with Rollup + esbuild
- Compresses with Brotli (level 11)
- Shows individual export sizes for tree-shakeable packages

## Stack

- **Backend**: Erlang/OTP with LFE (Lisp Flavored Erlang)
- **Analysis**: [camelcost](https://github.com/sajarin/camelcost)
- **Frontend**: Vanilla JS, single HTML file

## Run locally

```bash
rebar3 lfe compile
rebar3 shell
```

Server starts on port 3005.

## Deploy

```bash
fly deploy
```

## License

MIT
