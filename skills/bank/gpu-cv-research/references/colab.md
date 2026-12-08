# Google Colab via Orca

Use `orca-colab` when it is on `PATH`. For standalone use, replace `orca-colab` with `npx -y https://codeload.github.com/vzxxbacq/orca-colab/tar.gz/1a5345295e390b47165aa8cd708d71c22df2ee6f` and keep the remaining arguments.

For the optional Orca panel, install `vzxxbacq.colab` in Orca's plugin settings or on Linux run `orca-ide plugin install vzxxbacq.colab --json`. Orca returns the approval command if required. Leave the panel's optional native agent skill uninstalled.

## Preflight and sign-in

Run from the project directory so preflight and provisioning use the same guardrails.

```sh
orca-colab doctor --json
orca-colab status --json
orca-colab credits --json
```

Read JSON on stdout and diagnostics on stderr. Check OAuth and the effective policy in `doctor`. Respect allowed GPUs, concurrency limits, and the machine or project budget. Leave `.orca/colab.json` and machine policy to the user. If the guardrails are invalid, report the file and stop before provisioning.

If OAuth is missing or expired, have the user select **Sign in with Google** in the panel or run `orca-colab auth login`. They must select the Colab permission on the consent screen. For a browser on another machine, start `orca-colab auth login --no-browser`. Keep it running while the user opens the printed URL and copies the final loopback address. Complete the waiting sign-in on the CLI host with `orca-colab auth redirect "$redirect_url"`. The full redirect URL is a one-time credential. Keep it out of chat and logs.

`status` includes runtimes from other machines on the signed-in account. Check `origin`, `startedHere`, and reachability before using one. Use an existing runtime only if available for your job and leave other users' or agents' runtimes running. `credits` reports estimated Compute Units and budget use. On `BUDGET_REACHED`, report the relevant budget scope and estimate. An approved existing runtime can still be reused.

## Sync, jobs, and cleanup

- `sync` uploads the current directory, excluding `.git` and applying `.gitignore` and `.colabignore` as tar exclusion lists. Check excluded paths before upload, especially credentials and local datasets. Use the returned `remoteRoot` to locate outputs.
- A submitted job can continue after the local connection drops. Use `orca-colab job ls --session "$session" --json` or `orca-colab job logs --session "$session" "$job_id" --json` to recover status and logs. `pull` accepts a file or directory and extracts it into the local destination by basename.
- On `PROVISIONING_IN_PROGRESS`, retry after `retryAfterSeconds`. For transient capacity errors, wait or choose another GPU listed by `doctor`. If the runtime disappears, inspect `recentlyEnded` in `status` before provisioning and syncing again.
- Confirm `down` succeeded to stop spending Compute Units. On `in-use-elsewhere` or `use-unknown`, leave the runtime running and report the blocker. If deletion fails after sign-in expires, reauthenticate and retry or disconnect and delete the runtime from Colab.
