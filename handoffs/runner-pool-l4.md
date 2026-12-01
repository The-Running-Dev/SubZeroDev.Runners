# Handoff: L4, moving the org's repositories onto the pool

Read [docs/runner-pool-plan.md](../docs/runner-pool-plan.md) first; its decisions D1–D4 still bind. S1–S9 in
[runner-pool.md](runner-pool.md) built the pool and passed L3 on beast (2026-11-24). L4 moves the other
repositories' jobs onto it. **L4 is done (2026-11-26):** slices 1–5 and 8 are complete; optional slices 6 and 7 are done too.

## Where the repositories are (checked on GitHub, 2026-11-24)

Every job in the org's private repositories runs on GitHub-hosted runners. Each repository moved to the
self-hosted labels on 2026-10-30/31 and moved back on 2026-11-10 ("restore GitHub-hosted runners": HotCorners #219,
Licensing #70, Media #54, Cleaner `2b1963a`), so that it "no longer depends on local runner availability". The plan's
statement that the pool needs no workflow change no longer holds: every L4 move is a workflow change.

| Repository | Workflow / job | Runs on today | Selected through |
| --- | --- | --- | --- |
| Cleaner | `ci.yml` `dotnet` | `windows-latest`; utility jobs `ubuntu-latest` | ActionTemplates `dotnet.yml` inputs `os`, `utility-runs-on` |
| HotCorners | `ci.yml` `dotnet` | `windows-latest`; utility jobs `ubuntu-latest` | `dotnet.yml` inputs `os`, `utility-runs-on` |
| HotCorners | `claude-code-review.yml` | `ubuntu-latest` | `runs-on` |
| HotCorners | `release.yml` (`environment: release`) | `windows-latest` | `runs-on` |
| Licensing | `ci.yml` `linux`, `package` | `ubuntu-latest` | `runs-on` |
| Licensing | `ci.yml` `windows` | `windows-latest` | `runs-on` |
| Licensing | `ci.yml` `publish` | `ubuntu-latest` | `dotnet.yml` input `utility-runs-on` |
| Licensing | `container.yml` `image` | `ubuntu-latest` | ActionTemplates `container.yml` inputs `runs-on` (needs Docker), `utility-runs-on` |
| Licensing | `container.yml` `deploy` (`environment: production`) | `ubuntu-latest` | `runs-on` |
| Licensing | `claude-code-review.yml` | `ubuntu-latest` | `runs-on` |
| Media | `ci.yml` `web`, `linux` | `ubuntu-latest` | `runs-on` |
| Media | `ci.yml` `dotnet` | `windows-latest` | `dotnet.yml@v2` input `os` |
| Media | `ci.yml` `windows-package` | `windows-latest` | `runs-on` |
| Media | `release.yml` `release` (`environment: release`) | `windows-latest` | `runs-on` |
| HollowMoon | `build.yml` `build` | `windows-latest` | `runs-on` (PR #4, merged 2026-11-10, builds in BuildAgent) |
| HollowMoon | `release.yml` `build` (`environment: package-signing`), `publish` (`environment: release`) | `windows-latest` | `runs-on` |
| HollowMoon | `self-hosted-docs-smoke.yml` (manual) | `docs` on `subzerodev-linux`, `verify` on `ubuntu-latest` | `docs.yml` input `runs-on` |
| Architecture | `docs.yml` `docs` | `ubuntu-latest` (template default) | `docs.yml` input `runs-on` |

Repositories under The-Running-Dev (Dashboard, Notes, Infra, FileManager and others) cannot use the org's runners and
are outside L4. `SubZeroDev.Platform.Updater` is public and stays excluded (D1).

## Decisions for the owner

| | Question | Proposed | Why |
| --- | --- | --- | --- |
| D5 | How does a repository fall back to hosted runners when beast is down? | **(b)**, approved 2026-11-24: a repository variable per OS selects the runner; unset means hosted. | The 2026-11-10 move back was about availability. With (a), label-only `runs-on`, a job waits for beast for up to 24 hours and falling back takes a PR in each repository. With (b) it is one variable change, and no PR. |
| D6 | Do release, signing and deploy jobs move? | **Not in L4 by default.** Each one moves only on the owner's explicit yes, in L4-7. | They hold signing and publishing secrets and environment approvals. Slots run privileged dind (D1), so a workflow on the same host could reach them. |

## The switch (D5 (b))

- Repository variables are `SUBZERODEV_WINDOWS_RUNS_ON` and `SUBZERODEV_LINUX_RUNS_ON`.
  - The self-hosted values are `subzerodev-windows` and `subzerodev-linux`, the pool's existing labels.
  - They are repository variables. On the Free plan an organization variable does not reach a private repository
    (GitHub Docs, "Using secrets in GitHub Actions"), so each slice sets its own.
- Direct jobs use `runs-on: ${{ vars.SUBZERODEV_WINDOWS_RUNS_ON || 'windows-latest' }}`, and the same with the Linux variable and `ubuntu-latest`.
- Jobs that call an ActionTemplates workflow:
  - The list input becomes `os: ${{ format('["{0}"]', vars.SUBZERODEV_WINDOWS_RUNS_ON || 'windows-latest') }}`.
  - The label inputs (`runs-on`, `utility-runs-on`) take the Linux expression.
  - ActionTemplates gates rejected an expression in any `with:` input. [ActionTemplates #54](https://github.com/The-Running-Dev/GitHub-ActionTemplates/pull/54)
    (`a73c2e3`) lets the runner inputs (`os`, `pack-os`, `runs-on`, `utility-runs-on`) take one, so a caller pins
    `a73c2e3` or a later release.
- The slice sets the variable for the L2 run on its PR's head. Until the PR merges, main's workflows don't read the variable, so setting it early changes nothing there. The variable stays set after the merge, and clearing it is the rollback.

## Gate for each job

- A job that only changes runner (no stage moves into BuildAgent) needs **L2**:
  - its check passes on a pool slot, from the slice PR's own head, with the variable set;
  - with the variable cleared it passes on hosted runners once.
- L1 applies only when a stage moves into BuildAgent (L4-6).
- Each L2 run is linked in the slice PR, and the repository's row in the plan's validation table is updated.
- A job that fails on a slot and cannot be fixed inside that repository's slice stays hosted, with the cause recorded. It is not worked around in this repository's scripts without a separate slice.

## What to build (one PR per slice, in the repository it names, in order)

0. **Plan (this repository).** This handoff. Correct the plan's per-job rollout and validation tables to match the
   inventory above.
1. **Cleaner `ci.yml`.** Done 2026-11-24, [Cleaner #30](https://github.com/AbsoluteZeroDev/SubZeroDev.Cleaner/pull/30).
   - L2 on head `3fdc591`, [run 45487347854](https://github.com/AbsoluteZeroDev/SubZeroDev.Cleaner/actions/runs/45487347854):
     - hosted (variables cleared): attempt 1 passed;
     - pool (variables set): attempt 3 passed, with Test on `beast.win01` and Result on `beast.linux.02`.
   - Attempt 2 on the pool failed `On_this_machine_the_reported_total_matches_the_space_Windows_says_came_back`. The test measures free space on the whole C: volume, which beast shares with Dropbox, Docker and the other slots. It was 113 MiB off against a 100 MiB tolerance, and passed on rerun. It can fail again on beast.
   - Needed first:
     - [ActionTemplates #54](https://github.com/The-Running-Dev/GitHub-ActionTemplates/pull/54), so gates accept the runner expressions;
     - [Cleaner #31](https://github.com/AbsoluteZeroDev/SubZeroDev.Cleaner/pull/31), which fixed 14 CsWinRT1032 test-build errors from the `windows-latest` image of 2026-11-16. That image fails Cleaner's main too.
   - Cleaner's `Main` ruleset required secret-scanning alert resolution while secret scanning is off, which blocked every merge. The rule was removed on the owner's yes, matching HotCorners and Media.
   - Org variables don't reach private repositories on Free, so the later slices also use repository variables.
2. **HotCorners `ci.yml` and `claude-code-review.yml`.** Done 2026-11-25, [HotCorners #220](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/pull/220).
   - Both switched; the template pin moved from `314ba4f` (v2.0.0) to `a73c2e3` (#54). `release.yml` stays hosted (D6).
   - L2 on head `3c3262b`:
     - hosted (variables unset): [CI](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/actions/runs/45581726305/attempts/1) and [review](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/actions/runs/45581724664/attempts/1) attempt 1 passed;
     - pool (variables set): [CI attempt 2](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/actions/runs/45581726305/attempts/2) passed, with Test on `beast.win01` and Result on `beast.linux.02`; [review attempt 3](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/actions/runs/45581724664/attempts/3) passed on `beast.linux.02`.
   - The pool jobs first queued because every beast runner was offline: beast's clock had drifted (the WSL VM was about 4h20m behind), so the Linux tokens expired and `win01` failed to create a session. Resyncing the Windows clock, `wsl --shutdown` and restarting `win01` brought them back. Review attempt 2 lost its runner during that WSL restart.
   - On a Linux slot the review job uses its secrets. D1 allows this because the owner is the only writer.
3. **Licensing `ci.yml` (`linux`, `package`, `windows`), `container.yml` `image`, and `claude-code-review.yml`.** Done 2026-11-25, [Licensing #77](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/77) and [#78](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/78).
   - All five switched; the container template pin moved from `314ba4f` (v2.0.0) to `a73c2e3` (#54). Between the two, the template only gained a Portainer path in its own deploy job, which Licensing does not enable.
   - L2 on head `a099b9f`:
     - hosted (variables unset): [CI](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605650633/attempts/1), [Container](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605649712/attempts/1) and [review](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605649103/attempts/1) attempt 1 passed;
     - pool (variables set), attempt 2 passed on the first try: [CI](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605650633/attempts/2) with `linux` on `beast.linux.02`, `package` on `beast.linux.01` and `windows` on `beast.win01`; [Container](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605649712/attempts/2) Build and Result on `beast.linux.01`; [review](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45605649103/attempts/2) on `beast.linux.01`.
   - The Linux slots' dind provided Docker for the image builds, the acceptance topology and the PostgreSQL tests. `windows` ran the registry machine identity tests as 64- and 32-bit processes on `win01`.
   - The template's `Publish` (GHCR push) shares the `runs-on` input with `Build` and runs only on main. Its first pool run, [main run 45609867090](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45609867090), failed in the branch-tip gate: `The term 'gh' is not recognized`. The Linux slot image does not ship the `gh` CLI, and adding it is a change to this repository, not to Licensing, so the image's `Build` and `Publish` went back to hosted in [Licensing #78](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/78). `Result` (`utility-runs-on`) stays on the pool. Nothing was pushed or deployed for `eb10545`. After #78, [main run 45612715897](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45612715897) built and published on hosted, with `Result` on `beast.linux.02`, and [Infra deploy 45613121926](https://github.com/The-Running-Dev/SubZeroDev.Infra/actions/runs/45613121926) succeeded. The hosted `Deploy` job still failed: `infra-deploy` dispatched the Infra run, then got HTTP 404 reading it back. That job did not move, so the failure is outside L4.
   - Pool follow-up, done 2026-11-25: [Runners #43](https://github.com/The-Running-Dev/SubZeroDev.Runners/pull/43) added a pinned `gh` 2.103.3 to the Linux slot image, and [Licensing #79](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/79) moved `Build` and `Publish` back to the variable. [Main run 45661101149](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/45661101149) ran Build, Publish (branch-tip gate and GHCR push) and Result on `beast.linux.02`; `Deploy` stayed hosted and succeeded.
   - `container.yml` `deploy` (D6) moved in slice 7. `ci.yml` `publish` moved on 2026-11-30 in [Licensing #99](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/99) (`55523e9`): it passes `SUBZERODEV_LINUX_RUNS_ON` to the pinned `dotnet.yml` as `os` and `utility-runs-on`, so Pack, Publish and Post-publish run on `subzerodev-linux`. It runs only on a version tag, so its first pool run will be the next `v*` tag; the consumer check restores into an empty `NUGET_PACKAGES`, so the pool's shared cache cannot hide a bad push.
4. **Media `ci.yml` (`web`, `linux`, `dotnet`, `windows-package`).** Done 2026-11-26, [Media #71](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/pull/71).
   - All four switched. ActionTemplates v2.3.0 moved `v2` onto #54 first; `dotnet.yml@v2` stays a moving tag.
   - L2 on head `dfc164b`, [run 45684554656](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/45684554656):
     - hosted (variables unset): [attempt 1](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/45684554656/attempts/1) passed;
     - pool (variables set): [attempt 2](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/45684554656/attempts/2) passed `web` on `beast.linux.01`, `linux` and `dotnet` Result on `beast.linux.02`, and `dotnet` Test on `beast.win01`; `windows-package` failed on `win01`. [Attempt 3](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/45684554656/attempts/3) reran it and passed on `win01`.
   - `windows-package` failed because the Windows slots shared the user's TMP and TEMP. [Runners #46](https://github.com/The-Running-Dev/SubZeroDev.Runners/pull/46) gave each slot its own, and `win01` was updated before attempt 3.
   - Job times, hosted against pool: `dotnet` Test 22.0 min against 7.9 min; `windows-package` 11.5 against 7.4; `web` 5.1 against 11.5; `linux` 6.3 against 12.1. The two Linux jobs ran at the same time on one host, which shares its CPU with the Windows slot; the `wasm-tools` install still runs per job.
   - The Uno emsdk link under `%USERPROFILE%\.uno\emsdk` is shared by every Windows slot on a host and the owner's own builds. It points at the Emscripten pack of whichever .NET built first; the emsdk cache itself is per slot since #46. Fixed 2026-11-26: a job-started hook (`Repair-UnoEmsdkLink.ps1`) removes the link when its target is gone, so the next build relinks it to its own .NET.
   - Stays hosted: `release.yml` `release` (D6).
   - Media used most of the Windows minutes in October.
   - `dotnet` calls `dotnet.yml@v2`, a moving tag. The slice keeps the reference as it is; pinning it is that repository's own change.
     The switch needs a `v2` release that includes ActionTemplates #54 before this slice starts.
   - The `wasm-tools` workload install runs per job. Check its time on a slot against the hosted run.
5. **HollowMoon `build.yml`, `self-hosted-docs-smoke.yml` `verify`, and Architecture `docs.yml`.** Done 2026-11-26, [HollowMoon #7](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/pull/7) and [Architecture #5](https://github.com/AbsoluteZeroDev/SubZeroDev.Architecture/pull/5).
   - `build.yml` turns the throwaway-branch L2 from 2026-11-24 into the merged state.
   - Architecture passes the Linux expression as `runs-on` and `utility-runs-on`, pinned to ActionTemplates `a73c2e3` (#54); `docs.yml` is unchanged since v2.0.0.
   - HollowMoon L2 on head `6a2293c`:
     - `build`: [run 45865388300](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45865388300) passed hosted in [attempt 1](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45865388300/attempts/1) (2.2 min) and on `beast.win01` in [attempt 2](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45865388300/attempts/2) (2.1 min);
     - smoke `verify`: hosted in [run 45867565586](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45867565586) and on `beast.linux.01` in [run 45868495889](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45868495889), both passed.
   - The smoke's `expected_runner_*` inputs must name the slot that `docs` lands on. With two Linux slots that is a guess, so [run 45865486066](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/45865486066) failed `verify` on a mismatch and was redispatched.
   - Architecture L2 on head `1f120c9`, [run 45865380135](https://github.com/AbsoluteZeroDev/SubZeroDev.Architecture/actions/runs/45865380135): `docs / Build` passed hosted in [attempt 1](https://github.com/AbsoluteZeroDev/SubZeroDev.Architecture/actions/runs/45865380135/attempts/1) (2.4 min) and on `beast.linux.01` in [attempt 2](https://github.com/AbsoluteZeroDev/SubZeroDev.Architecture/actions/runs/45865380135/attempts/2) (5.8 min).
   - Stays hosted: HollowMoon `release.yml` (D6). Architecture `Deploy` is skipped (`deploy: false`).
6. **BuildAgent stages (optional, one PR per project).**
   - Only after that job passes L2 on the pool.
   - Each move needs L1 and L2: HotCorners non-UI tests, Cleaner, and Media `dotnet`/`windows-package`, if they cross-build. HollowMoon was done in PR #4.
   - Skipping this slice leaves L4 complete.
   - Started 2026-11-26. The owner chose to run these stages through ActionTemplates `dotnet.yml`, so the template changes first (this overrides "Unchanged" for ActionTemplates).
   - Done: ActionTemplates [#57](https://github.com/The-Running-Dev/GitHub-ActionTemplates/pull/57), released as [v2.4.0](https://github.com/The-Running-Dev/GitHub-ActionTemplates/releases/tag/v2.4.0) (#58). `dotnet.yml` takes `image-os` and `image` (BuildAgent 2.1.0 by digest; `Test` only, `Pack` stays on the runner) and `split-tests-by-platform` (Windows runners test only `net*-windows`/.NET Framework test projects, the others the rest). `gates` accepts an expression in `image-os`. Its self-test runs the split on `ubuntu-latest` in the image and on `windows-latest`.
   - Done: HotCorners [#221](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/pull/221) (2026-11-27). Core.Tests runs in the image on `subzerodev.runner.linux.beast.01`, App and Platform tests on `subzerodev.runner.windows.beast.win01`. On Linux, `Path.IsPathFullyQualified` rejected `C:\` paths, so the Core path check now applies Windows rules on any OS. L1 in the image and on Windows; L2 on the pool only, as the repository variables point PRs at the pool (hosted rests on ActionTemplates #57's self-test). The Windows job needs beast's top-right screen corner free for the window-protection tests.
   - Done: Cleaner [#32](https://github.com/AbsoluteZeroDev/SubZeroDev.Cleaner/pull/32) (`673fefb`, 2026-11-27). Core tests run in the image, Windows-only tests on Windows. On Linux, Core split paths on the wrong separator; it is fixed in that PR, which also adds `gates.json`. L1 in the image and on Windows. L2 on the pool: tests on `subzerodev.runner.windows.beast.win01` and `subzerodev.runner.linux.beast.01`, `Result` on `subzerodev.runner.linux.beast.02`.
   - Done: Media [#72](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/pull/72) (`765068a`, 2026-11-27). Every `dotnet` test project runs both in the image and on Windows (owner's choice); `windows-package` stays on Windows. Linux fixes:
     - the decoder worker split `APP_CONTEXT_DEPS_FILES` on `Path.PathSeparator`, but the host joins it with `;` on every OS;
     - the orphan check took `/` as every Unix path's volume root;
     - the Linux libexif reports EXIF Orientation as an unknown value.
     Windows-only test assumptions now state each platform's behavior. L1 in the image and on Windows. L2 on the pool, [run 46044699137](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/46044699137):
     - Linux tests passed on `subzerodev.runner.linux.beast.02` in attempt 2.
     - Windows tests and `windows-package` passed on `subzerodev.runner.windows.beast.win01`.
   - Observed on beast during Media:
     - Under load, the image's tests run about 3–5 times slower than locally (Core 3m50 against 47 s). Timing tests failed on CI but passed locally, a different set on each attempt: the edit worker's 5 s handshake (the tests now wait 60 s), MCP connects returning 499, and the 60 s bar for hashing 1000 images. A rerun passed.
       - Cause: other jobs running on beast at the same time, not the per-slot limits. All five suites passed in a container capped at 4 CPUs and 4 GiB.
       - Fixed in Media [#73](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/pull/73) (`f78f956`, 2026-11-29). The MCP test client no longer gives up on the 5 s `server/discover` probe, which came back as HTTP 499 when cut short; initialization keeps its 60 s bound. The hashing bar is now 180 s and the grouping bar 15 s. L2 on the pool, [run 46287689044](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/46287689044), passed in attempt 1: Linux tests and `web` on `subzerodev.runner.linux.beast.01`, `linux` on `subzerodev.runner.linux.beast.02`, Windows tests and `windows-package` on `subzerodev.runner.windows.beast.win01`.
     - One `windows-package` attempt failed in its post steps because `_actions` was missing on `win01`; the rerun passed.
     - 2026-11-29: both Linux slots went offline after a Docker Desktop update from 4.99.0 to 4.100.1 (14:06 UTC) failed to enable Windows features (DISM `0x8000ffff`) and rolled back. Docker's own update settings were already off (`DisableUpdate` true, `AutoDownloadUpdates` false); what started the install is not in the remaining logs. Docker Desktop then waited on its error dialog, and the Linux engine and WSL distros stayed stopped. `docker desktop start` and `restart` over SSH did not clear it; clicking **Continue** on beast's console brought both slots back.
   - Next: slice 6 is done for the `dotnet.yml` projects.
   - Licensing and HollowMoon are not on `dotnet.yml`; moving them is a separate owner decision.
7. **Release, signing and deploy jobs (D6).**
   - Only for the jobs the owner names: HotCorners and Media `release.yml`, HollowMoon `release.yml` (`package-signing`, `release`), and Licensing `container.yml` `deploy` (`production`).
   - Each keeps its environment and protection rules.
   - The first run of each is dispatched by the owner.
   - Started 2026-11-30. The owner named all four. Each job's `runs-on` now reads the repository's D5 variable, already set to the pool; environments, secrets, triggers and steps are unchanged:
     - HotCorners [#222](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/pull/222) (`bcf404c`): `release.yml` `release`.
     - Media [#74](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/pull/74) (`3acb978`): `release.yml` `release`, and `docs/self-hosted-runners.md` no longer says releases always run hosted.
     - HollowMoon [#10](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/pull/10) (`153dc64`): `release.yml` `build` (`package-signing`) and `publish` (`release`).
     - Licensing [#98](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/98) (`becaf2e`): `container.yml` `Deploy` (`production`). `Deploy` runs only on a push to main, and `production` has a branch policy but no required reviewer, so the merge itself started its first pool run, [run 46324001974](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/46324001974). On the pool the job dispatched Infra `deploy.yml` and read the run back, so the pool side works. The Infra run, [46325803670](https://github.com/The-Running-Dev/SubZeroDev.Infra/actions/runs/46325803670), never started: its hosted `ubuntu-latest` job was refused because an Actions budget blocks further use on The-Running-Dev. That is outside L4. Re-run the Licensing `Deploy` once the budget allows, or move Infra `deploy.yml` onto a runner it can use.
       - 2026-11-30: Infra moved to the org as [AbsoluteZeroDev/SubZeroDev.Infra](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra). [Infra #16](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra/pull/16) (`c165f18`) points `ci.yml` (`module`, `mail-dns`) and `deploy.yml` at `SUBZERODEV_LINUX_RUNS_ON`, set to `subzerodev-linux`. The org's `Default` runner group serves every org repository, so no repository-scoped slot is needed: the `linux.repositorySlots` support from #61 stays unused, and the `infra` slot added on beast was removed before it registered. On the pool, [CI 46460685791](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra/actions/runs/46460685791) passed on `beast.linux.01` and `.02`, and [Deploy 46469001298](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra/actions/runs/46469001298) (Dashboard) passed on `beast.linux.01`: skopeo, the Portainer redeploy and its checks.
       - The Linux image now ships skopeo 1.9.3 (#61), so Infra's `Install skopeo` step finds it; beast's `linux-01` and `linux-02` run that image since 2026-11-30.
       - 2026-12-01: the Licensing `Deploy` passed on the pool. Re-running 46324001974 could not work: a re-run keeps its commit, which still dispatched to `The-Running-Dev/SubZeroDev.Infra`; [Licensing #100](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/100) (`91a11bd`) points the dispatch at the org. Its run, [46473238626](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/46473238626), first got HTTP 401 because `INFRA_DISPATCH_TOKEN` (`production` environment) was no longer accepted; the owner replaced it. Attempt 2 dispatched Infra [46636701030](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra/actions/runs/46636701030), which redeployed stack 35, but beast's Windows clock jumped back about 15h42m mid-check, killing the step and taking all three beast runners offline. w32tm was falling back to the local CMOS clock; it now syncs from `time.windows.com,0x8`, and the runners came back. Attempt 3 passed, with Infra [46640258515](https://github.com/AbsoluteZeroDev/SubZeroDev.Infra/actions/runs/46640258515); `licensing.subzerodev.com/health/ready` reports `91a11bd`. The cause of the clock jump is unknown.
   - None of these can run from a PR, so L2 is each job's first real run: a version tag for HotCorners and Media, a dispatch on main for HollowMoon. Checked on `win01` 2026-11-30, without a release:
     - Packaging: Media's `windows-package` ran the same `Pack-Application.ps1` (vpk 1.2.161, the version all three repositories pin) and `Test-Package.ps1` on `win01` and passed ([CI on main](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/workflows/ci.yml), 2026-11-29).
     - Signing that runs today: no release environment sets `VELOPACK_SIGN_PARAMS`, `VELOPACK_AZURE_SIGN_FILE` or `VELOPACK_SIGN_TEMPLATE`, so no Authenticode signing runs. The signing that does run passed on beast with throwaway keys, under `win01`'s user and PATH: updater publisher signatures (P-256 PEM via .NET in pwsh 7.6.10), and HollowMoon's SSH-signed tag (`git tag -s` and `verify-tag` through OpenSSH `ssh-keygen`, after the same `icacls` restriction).
     - Authenticode later: there is no Windows SDK `signtool`, and none is needed. vpk 1.2.161 ships `vendor\signing\signtool.exe` and the Azure Trusted Signing dlib.
     - Still unexercised before the first real run: the secrets themselves, `gh release` against each `.Releases` repository, and the nuget.org updater 0.1.0 gate.
   - 2026-12-01, first real runs on the pool:
     - Media `v0.1.0-preview.3`: [release 46708553563](https://github.com/AbsoluteZeroDev/SubZeroDev.Media/actions/runs/46708553563) attempt 1 failed on `win01` with MSB3030 (path too long). beast had `LongPathsEnabled=0`; it is now 1 (set over SSH, read back), and attempt 2 passed on `win01`. The prerelease and its 10 assets are in [SubZeroDev.Media.Releases](https://github.com/The-Running-Dev/SubZeroDev.Media.Releases/releases/tag/v0.1.0-preview.3). The same value was also set on bstyle by mistake and left on; it is harmless there.
     - HotCorners `v1.0.0-preview.4`: [#223](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/pull/223) first failed 9 corner-hold tests in `Platform.Tests` on `win01` because a desktop window on beast covered the top-right corner. The Windows test job needs beast's corners clear; after the owner cleared it the rerun passed and #223 merged (`9eb758f`). [Release 46715833121](https://github.com/AbsoluteZeroDev/SubZeroDev.HotCorners/actions/runs/46715833121) passed on `win01`; the prerelease and its 10 assets are in [SubZeroDev.HotCorners.Releases](https://github.com/The-Running-Dev/SubZeroDev.HotCorners.Releases/releases/tag/v1.0.0-preview.4).
     - HollowMoon: [release 46702517797](https://github.com/AbsoluteZeroDev/SubZeroDev.HollowMoon/actions/runs/46702517797), dispatched without publishing, passed `build` on `win01`; `publish` was skipped by design.
     - Licensing `v0.1.1` ([run 46709548658](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/actions/runs/46709548658)), the first pool run of `ci.yml` `publish`: attempt 1 got HTTP 403 pushing to GitHub Packages, because each package's **Manage Actions access** did not give the repository Write. The owner granted it for all five packages; attempt 2 pushed `0.1.1` of Client, Client.Transport, Domain, Verification and MachineIdentity.Windows. `Post-publish` then failed on `linux.beast.01` with NU1101 (`Microsoft.WindowsDesktop.App.Ref` not in the feed): the consumer check builds a `net10.0-windows` project and, on Linux, needs that targeting pack from nuget.org. It went unnoticed because the check ran on Windows before Licensing #64 moved `publish` to the shared `dotnet.yml`. [Licensing #102](https://github.com/AbsoluteZeroDev/SubZeroDev.Licensing/pull/102) maps only that pack to nuget.org; checked against the published 0.1.1 in a throwaway `subzerodev-runner-linux:local` container on beast. The `GitHub release` job was skipped, so the `v0.1.1` GitHub release does not exist yet; the packages do.
   - Rollback is restoring the fixed label in that workflow. Clearing the variable would also move CI back to hosted.
8. **Record (this repository).** Done 2026-11-26: L4 is done.
   - The validation table gets one L4 row per repository ([runner-pool-plan.md](../docs/runner-pool-plan.md#l4-by-repository)).
   - Checked on 2026-11-26 against each repository's main: every non-release job except Licensing `publish` (moved 2026-11-30, Licensing #99) reads its D5 variable (the HollowMoon smoke's `docs` uses the fixed `subzerodev-linux` label), and every variable those jobs read is set.
   - Stay hosted: none. The D6 jobs moved in slice 7 and Licensing `ci.yml` `publish` in Licensing #99, both 2026-11-30. All have now run on the pool (2026-12-01, slice 7): Licensing `Deploy`, the Media and HotCorners releases and HollowMoon `build` passed; Licensing `publish` pushed its packages but failed `Post-publish` (fixed by Licensing #102). HollowMoon `publish` has not run.
   - Slices 6 and 7 are optional. Slice 6 ran 2026-11-26 to 2026-11-27 and slice 7 on 2026-11-30 (see above).
   - L4 is done when every non-release job has passed L2 on the pool or has a recorded reason to stay hosted.
   - 2026-12-01: beast moved to BuildAgent 2.2.0 (`sha256:973a1d65…`, [#65](https://github.com/The-Running-Dev/SubZeroDev.Runners/pull/65)) with `Manage-RunnerHost.ps1 -Action Update -Version 2.2.0` on `bc5e36e`, exit 0. It wrote the digest into `runners.local.json` and the inventory, rebuilt `subzerodev-runner-linux:local`, and updated `linux-01`, `linux-02` (still dind, privileged, on their own `dind` volumes) and `win01` (clone synced to `bc5e36e`), each through drain, change, resume, verify and commit. The two Linux runners stayed online and idle. `win01` went offline when the SSH session ended (since 15:26Z): Windows OpenSSH ends every process a session started, including the supervisor that Update restarted. [#68](https://github.com/The-Running-Dev/SubZeroDev.Runners/pull/68) makes those starts refuse or defer over SSH. The owner ran `Manage-RunnerHost.ps1 -Action AutoStart` from beast's console the same day, and all three runners were online and idle again.
     - Over SSH the first two attempts were refused before anything changed: `buildx imagetools inspect` went through Docker's `desktop` credential helper, which fails without an interactive logon session (`A specified logon session does not exist`). Removing `credsStore` from a copied config did not help, because the CLI then picks the Windows helper by itself. The run that passed used a throwaway `DOCKER_CONFIG` whose `credsStore` was a stub helper that reports no credentials, so the public image resolved anonymously; the stub was deleted afterwards. Docker Desktop's own config was not changed. A host update started from beast's console does not need this.

## Unchanged

- The pool's labels, BuildAgent, ActionTemplates beyond #54 (except slice 6, #57), and every `environment:` with its protection rules.
- Triggers, secrets and artifact retention in each workflow.
- No repository variable is set before its slice starts.
