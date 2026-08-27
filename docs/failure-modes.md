# Failure modes observed in production migrations

## CIM/WMI enumeration never returns

- **Symptom:** preflight prints its process-check stage and then becomes idle indefinitely.
- **Root cause:** an unbounded CIM query blocks the controller.
- **Fix:** run process discovery behind a finite timeout and return `PROCESS_SNAPSHOT_TIMEOUT`.
- **Gate:** no directory operation may start without a completed process snapshot.
- **Test:** inject a non-completing snapshot provider and assert bounded failure.

## Task Scheduler stops the wrapper but leaves Python alive

- **Symptom:** the task becomes Ready while the worker still owns its network connection.
- **Root cause:** stopping the scheduled action does not guarantee termination of detached descendants.
- **Fix:** capture the full parent/child tree and stop children before parents.
- **Gate:** matching process count must remain zero during a quiet period.
- **Test:** model wrapper, launcher and worker processes and verify stop order.

## PID exits between discovery and Stop-Process

- **Symptom:** `NoProcessFoundForGivenId` incorrectly aborts a successful shutdown.
- **Root cause:** normal process-exit race.
- **Fix:** classify a missing PID as `PROCESS_ALREADY_EXITED`; final zero-process state decides success.
- **Gate:** access denial still fails closed.
- **Test:** remove the PID after discovery and before the stop call.

## Editor watcher prevents directory rename

- **Symptom:** same-volume rename fails with Access Denied after the service stops.
- **Root cause:** an editor, shell, watcher or agent keeps a current directory or handle below the source.
- **Fix:** run the controller outside the source and perform a reversible rename probe.
- **Gate:** migration stops before partial moves when the probe fails.
- **Test:** hold a directory handle in a fixture and assert bounded failure.

## Linked worktree metadata breaks after movement

- **Symptom:** `.git` points to an old administrative directory.
- **Root cause:** repository and linked worktree paths moved without repair.
- **Fix:** use `git worktree move` followed by `git worktree repair` from the relocated primary repository.
- **Gate:** verify `git-dir`, `common-dir`, top-level and clean production status.
- **Test:** create an isolated primary repository plus linked worktree and move both.

## Wrong WorkingDirectory causes ModuleNotFoundError

- **Symptom:** the new Python executable exists but cannot import the application package.
- **Root cause:** the health or preflight command runs from the controller directory.
- **Fix:** every external command receives an explicit project WorkingDirectory.
- **Gate:** import checks must run from the relocated production root.
- **Test:** prove failure outside the fixture root and success inside it.

## Rollback health check starts too early

- **Symptom:** rollback reports failure although the worker becomes healthy shortly afterward.
- **Root cause:** health verification races initialization of the listener and health file.
- **Fix:** use a bounded readiness loop before health and deep-health commands.
- **Gate:** require PID stability, listener readiness and a refreshed health timestamp.
- **Test:** inject delayed readiness and a timeout case.

## Partial-stage rollback reports an original path occupied

- **Symptom:** rollback fails after only virtual environments or one directory moved.
- **Root cause:** rollback assumes every migration stage completed.
- **Fix:** record stage completion and make reversal conditional and idempotent.
- **Gate:** never overwrite an existing original path.
- **Test:** inject failure after each stage and verify the exact prior layout.
