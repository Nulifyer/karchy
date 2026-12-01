# CI clock

GitHub starts this repository's scheduled workflows hours late or not at all. The CI clock is a small container that starts them on time through GitHub's API (D-225). It runs on any always-on Docker host; these steps use Portainer.

What it starts is in [`schedule`](schedule), in UTC:

- `hyprland.yml` every 15 minutes
- `release.yml` (the daily native rebuild) at 06:17
- `upkeep.yml` at 07:43
- `promote.yml` at 08:13

GitHub's own schedules stay in the workflows as a backup. A run started twice finds nothing to do.

## 1. Make the token

On GitHub: Settings › Developer settings › Personal access tokens › Fine-grained tokens › Generate new token.

- **Token name:** `karchy ci-clock`
- **Expiration:** No expiration. With a date, the clock stops on that day and the "CI clock stopped" issue opens.
- **Repository access:** Only select repositories › `Nulifyer/karchy`
- **Permissions:** Repository permissions › Actions › Read and write. Leave everything else at No access (Metadata: Read-only is added by itself).

Copy the token. GitHub shows it only once.

The token can start, cancel and re-run this repository's workflows. It can't push code, read secrets or publish packages.

## 2. Add the stack in Portainer

[`compose.yaml`](compose.yaml) is the whole stack: stock Alpine, with the schedule and the script inside it. Nothing is built and nothing else is needed.

1. Portainer › Stacks › Add stack. **Name:** `ci-clock`. **Build method:** Web editor.
2. Paste all of [`compose.yaml`](compose.yaml) into the editor.
3. **Environment variables** › Add an environment variable: name `GITHUB_TOKEN`, value the token.
4. Deploy the stack.

On its first start the container installs bash, curl and jq, then starts the clock.

Without Portainer: `GITHUB_TOKEN=<token> docker compose -f compose.yaml up -d`.

## 3. See it work

- **Portainer › Containers:** `ci-clock` shows healthy a minute or two after it starts.
- **Its logs:** the line that starts `started:` lists the schedule (`started: 4 workflow(s) of Nulifyer/karchy: hyprland.yml every 15m; …`), then one line per dispatch: `dispatched hyprland.yml on main`.
- **GitHub › Actions › hyprland:** a new run every 15 minutes, its event `workflow_dispatch`.

The container shows **unhealthy** while a dispatch keeps failing, with the reason in its log:

- `HTTP 401`: the token is wrong, expired or revoked. Make a new one and change `GITHUB_TOKEN` in the stack.
- `HTTP 404`: the workflow doesn't exist on `main`, or the token can't see the repository.
- Retries: a server error or a network problem is tried again after 15 s, 30 s, 1, 2 and 4 minutes.

If the clock stops altogether, the daily upkeep run opens the issue "CI clock stopped" after 3 hours without a dispatched `hyprland` run, and closes it when they come back.

## Changing the schedule

Edit [`schedule`](schedule) (or [`ci-clock`](ci-clock)), run `tools/ci-clock/make-compose` and commit both with `compose.yaml`. In Portainer, open the `ci-clock` stack › Editor, paste the new `compose.yaml` over the old one and Update the stack. Check that the `started:` line in the new container's log lists the change. A daily run missed while the clock was down is started when it comes back, if it was due earlier that day.

## Testing

`tests/ci-clock.sh` runs the clock against a stand-in for GitHub's API and checks that `compose.yaml` is up to date; `tests/ci-clock.sh . --container` also starts `compose.yaml` with podman-compose or docker compose (without one, its entrypoint with `podman run`).
