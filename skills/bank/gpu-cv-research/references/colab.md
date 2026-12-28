# Google Colab

Use Google's [`colab` CLI](https://github.com/googlecolab/google-colab-cli) (Linux and macOS). Install it with `uv tool install google-colab-cli` if it is missing. Check `colab <command> --help` before relying on a flag.

## Preflight and sign-in

```sh
colab sessions
colab usage
```

Any command that needs an account starts the OAuth sign-in. Let the user complete it. The redirect URL is a one-time credential: keep it out of chat and logs.

`sessions` lists the active runtimes on the signed-in account, including ones this job did not start. Use an existing runtime only if it is available for your job, and leave other users' or agents' runtimes running. `usage` shows the Compute Unit balance and rate. Respect the machine or project budget and stop to ask when it is reached.

## Files, jobs and cleanup

- `exec -f` sends the local script to the remote kernel, so the script itself needs no upload. Send its other inputs one file at a time with `colab upload -s "$session" <local> <remote>`; pack a directory into an archive first. Leave out credentials and local datasets that must stay local.
- `colab run --gpu T4 train.py` provisions a runtime, runs one script and releases the runtime. Use a named session when you need to download outputs.
- `colab status -s "$session"` shows the runtime state and `colab log -s "$session"` its history. `colab ls` lists remote files.
- If the requested GPU has no capacity, wait or choose another allowed GPU. If the runtime disappears, check `colab sessions` before starting another one.
- Confirm with `colab sessions` that `stop` released the runtime, so it stops spending Compute Units. If it cannot be stopped from the CLI, disconnect and delete the runtime in Colab.
