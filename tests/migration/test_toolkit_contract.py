from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools" / "migration"


def scripts():
    return list(TOOLS.glob("*.ps1")) + list(TOOLS.glob("*.psm1"))


def combined_text():
    return "\n".join(path.read_text(encoding="utf-8") for path in scripts())


def test_public_names_are_generic():
    names = {path.name for path in scripts()}
    assert names == {
        "Invoke-ServiceMigration.ps1",
        "Invoke-ServiceRollback.ps1",
        "MigrationToolkit.psm1",
        "New-ScheduledTaskDefinition.ps1",
        "New-ServiceVirtualEnvironments.ps1",
    }


def test_no_internal_number_or_machine_path():
    text = "\n".join(
        path.read_text(encoding="utf-8")
        for path in ROOT.rglob("*")
        if path.is_file()
        and ".git" not in path.parts
        and path.suffix.lower() in {".md", ".ps1", ".psm1", ".py", ".txt"}
    )
    assert re.search(r"AI00[124]", text, re.I) is None
    assert re.search(r"[A-Z]:\\", text) is None
    sid_pattern = r"S-1" + r"-5-[0-9-]{10,}"
    assert re.search(sid_pattern, text) is None


def test_fail_closed_execution_switches():
    migration = (TOOLS / "Invoke-ServiceMigration.ps1").read_text(encoding="utf-8")
    rollback = (TOOLS / "Invoke-ServiceRollback.ps1").read_text(encoding="utf-8")
    for text in (migration, rollback):
        assert "[switch]$Execute" in text
        assert "[switch]$ApprovedDowntime" in text
        assert "-not $Execute -or -not $ApprovedDowntime" in text


def test_timeout_and_process_race_contracts():
    text = (TOOLS / "MigrationToolkit.psm1").read_text(encoding="utf-8")
    assert "PROCESS_SNAPSHOT_TIMEOUT" in text
    assert "COMMAND_TIMEOUT" in text
    assert "PROCESS_ALREADY_EXITED" in text
    assert "PROCESS_TREE_RESPAWNED" in text


def test_worktree_and_integrity_contracts():
    migration = (TOOLS / "Invoke-ServiceMigration.ps1").read_text(encoding="utf-8")
    assert "worktree move" in migration
    assert "worktree repair" in migration
    assert "Get-FileHash -Algorithm SHA256" in migration
    assert "Assert-SqliteIntegrity" in migration
    assert "ENV_ACL_INHERITANCE_ENABLED" in migration
    assert "Test-RenameReadiness" in migration


def test_task_definition_is_parameterized():
    text = (TOOLS / "New-ScheduledTaskDefinition.ps1").read_text(encoding="utf-8")
    for marker in ("$TaskName", "$Executable", "$WorkingDirectory", "$RunAsUser", "S4U", "IgnoreNew"):
        assert marker in text


def test_dry_run_is_non_mutating(tmp_path):
    for name in ("dev", "prod", "state"):
        (tmp_path / name).mkdir()
    python = tmp_path / "python.exe"
    python.write_bytes(b"")
    command = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        str(TOOLS / "Invoke-ServiceMigration.ps1"), "-SourceDev", str(tmp_path / "dev"),
        "-SourceProd", str(tmp_path / "prod"), "-SourceState", str(tmp_path / "state"),
        "-TargetRoot", str(tmp_path / "target"), "-PythonExe", str(python),
        "-RunAsUser", "EXAMPLE\\service-user", "-WorkerCommandPattern", "example.worker",
        "-TaskName", "ExampleServiceTask",
    ]
    result = subprocess.run(command, capture_output=True, text=True, encoding="gbk", errors="replace", timeout=20)
    assert result.returncode == 0
    assert "DRY_RUN=PASS" in result.stdout
    assert not (tmp_path / "target").exists()


def test_invalid_path_fails_closed(tmp_path):
    command = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        str(TOOLS / "Invoke-ServiceMigration.ps1"), "-SourceDev", "", "-SourceProd", str(tmp_path),
        "-SourceState", str(tmp_path), "-TargetRoot", str(tmp_path / "target"), "-PythonExe", str(tmp_path),
        "-RunAsUser", "EXAMPLE\\service-user", "-WorkerCommandPattern", "example.worker", "-TaskName", "ExampleServiceTask",
    ]
    result = subprocess.run(command, capture_output=True, text=True, encoding="gbk", errors="replace", timeout=20)
    assert result.returncode != 0
    assert "INVALID_PATH=SourceDev" in (result.stdout + result.stderr)


def test_failure_modes_documented():
    text = (ROOT / "docs" / "failure-modes.md").read_text(encoding="utf-8")
    for marker in ("CIM/WMI", "NoProcessFound", "Access Denied", "ModuleNotFoundError", "Rollback health"):
        assert marker in text


def test_forbidden_artifacts_absent():
    forbidden = {".env", "migration-result.txt"}
    assert not any(path.name in forbidden or path.suffix in {".db", ".xml", ".json"} for path in ROOT.rglob("*") if path.is_file())


def run_powershell(command: str):
    return subprocess.run(
        ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", command],
        capture_output=True,
        text=True,
        encoding="gbk",
        errors="replace",
        timeout=20,
    )


def test_process_exit_race_is_success():
    module = TOOLS / "MigrationToolkit.psm1"
    command = (
        f"Import-Module '{module}' -Force; "
        "$p=[pscustomobject]@{ProcessId=2147483000;ParentProcessId=0;CommandLine='fixture'}; "
        "Stop-ProcessTreeFailClosed @($p) -TimeoutSeconds 1 -QuietSeconds 0"
    )
    result = run_powershell(command)
    assert result.returncode == 0
    assert "PROCESS_ALREADY_EXITED=2147483000" in result.stdout


def test_external_command_timeout_is_bounded():
    module = TOOLS / "MigrationToolkit.psm1"
    command = (
        f"Import-Module '{module}' -Force; "
        "Invoke-BoundedCommand -FilePath 'powershell.exe' "
        "-Arguments @('-NoProfile','-Command','Start-Sleep -Seconds 3') "
        f"-WorkingDirectory '{ROOT}' -TimeoutSeconds 1"
    )
    result = run_powershell(command)
    assert result.returncode != 0
    assert "COMMAND_TIMEOUT=powershell.exe" in (result.stdout + result.stderr)


def test_rollback_dry_run_is_non_mutating(tmp_path):
    command = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        str(TOOLS / "Invoke-ServiceRollback.ps1"), "-OriginalDev", str(tmp_path / "old-dev"),
        "-OriginalProd", str(tmp_path / "old-prod"), "-OriginalState", str(tmp_path / "old-state"),
        "-TargetRoot", str(tmp_path / "target"), "-BackupRoot", str(tmp_path / "backup"),
        "-TaskName", "ExampleServiceTask",
    ]
    result = subprocess.run(command, capture_output=True, text=True, encoding="gbk", errors="replace", timeout=20)
    assert result.returncode == 0
    assert "ROLLBACK_DRY_RUN=PASS" in result.stdout
    assert list(tmp_path.iterdir()) == []


def test_linked_worktree_move_and_repair(tmp_path):
    primary = tmp_path / "primary"
    linked = tmp_path / "linked"
    moved = tmp_path / "moved-linked"
    primary.mkdir()
    subprocess.run(["git", "init", "-b", "main"], cwd=primary, check=True, capture_output=True)
    subprocess.run(["git", "config", "user.name", "Fixture"], cwd=primary, check=True)
    subprocess.run(["git", "config", "user.email", "fixture@example.invalid"], cwd=primary, check=True)
    (primary / "fixture.txt").write_text("fixture", encoding="utf-8")
    subprocess.run(["git", "add", "fixture.txt"], cwd=primary, check=True)
    subprocess.run(["git", "commit", "-m", "fixture"], cwd=primary, check=True, capture_output=True)
    subprocess.run(["git", "worktree", "add", "--detach", str(linked)], cwd=primary, check=True, capture_output=True)
    subprocess.run(["git", "worktree", "move", str(linked), str(moved)], cwd=primary, check=True, capture_output=True)
    subprocess.run(["git", "worktree", "repair", str(moved)], cwd=primary, check=True, capture_output=True)
    assert subprocess.run(["git", "rev-parse", "--is-inside-work-tree"], cwd=moved, check=True, capture_output=True, text=True).stdout.strip() == "true"
