# Windows/Python Service Migration Toolkit

Production-grade migration tools for moving a long-running Windows/Python service from separate development, production and state directories into a single structured root.

The toolkit is based on a real production migration and emphasizes **fail-closed checks**, **rollback-first design**, and preservation of state integrity. It is not the source repository of the service used as the case study.

## What it protects

- complete process-tree shutdown, including detached Python children;
- bounded CIM and external-command execution;
- race-safe handling when a PID exits before `Stop-Process`;
- same-volume rename readiness before partial migration begins;
- linked Git worktree move and repair;
- Task Scheduler definition backup and restoration;
- SQLite and environment-file SHA-256 verification;
- dry-run by default and explicit downtime approval for writes;
- Windows PowerShell 5.1 compatibility.

## Layout

```text
tools/migration/          reusable PowerShell toolkit
tests/migration/          automated safety and contract tests
examples/fba-shipment-sync/ sanitized production case study
docs/failure-modes.md     observed Windows failure modes
docs/rollback-strategy.md rollback contract
```

## Quick dry run

```powershell
.\tools\migration\Invoke-ServiceMigration.ps1 `
  -SourceDev <DEV_PATH> -SourceProd <PROD_PATH> -SourceState <STATE_PATH> `
  -TargetRoot <TARGET_ROOT> -PythonExe <PYTHON_EXE> -RunAsUser <RUN_AS_USER> `
  -WorkerCommandPattern <SAFE_PROCESS_PATTERN> `
  -TaskName <TASK_NAME>
```

Without both `-Execute` and `-ApprovedDowntime`, the entry point performs validation and exits without moving directories.

## Safety model

1. Freeze service, Git and data baselines.
2. Export rollback metadata before moving anything.
3. Disable restart sources and stop only the selected process tree.
4. Require zero matching processes for a quiet period.
5. Probe directory rename readiness.
6. Move the linked worktree, primary repository and unique state.
7. Repair Git metadata and verify hashes.
8. Restore the prior layout immediately when a mandatory gate fails.

See [rollback strategy](docs/rollback-strategy.md) before any production use.

## Testing

```powershell
python -m pytest tests/migration -q
git diff --check
```

## License

No open-source license has been selected. Public availability alone does not grant permission to copy, modify or redistribute the code.
