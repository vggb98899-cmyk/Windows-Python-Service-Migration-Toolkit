# Rollback strategy

Rollback is part of the migration contract, not an emergency afterthought.

## Required recovery assets

- source and target path manifest;
- pre-migration commit identifiers and worktree topology;
- Task Scheduler XML exports kept outside the public repository;
- SHA-256 manifest for every protected database and environment file;
- preserved original virtual environments or reproducible dependency inputs;
- stage journal describing the last completed mutation.

## Rollback triggers

Rollback immediately on worktree failure, state hash mismatch, environment ACL change, failed preflight, missing worker, duplicate listener, incorrect task path, stale writes to the old state root, or failure to prove process-tree shutdown.

## Order

1. Prevent scheduled restart and confirm the migrated worker is absent.
2. Restore the unique state directory without creating a second writable copy.
3. Move the linked production worktree back.
4. Move the primary development repository back and repair worktree metadata.
5. Restore virtual environments or rebuild from frozen inputs.
6. Restore Task Scheduler definitions.
7. wait for readiness, then run health and deep-health checks.
8. verify hashes, Git status, process counts and network listeners.

Rollback must fail closed when an original path already exists. Never overwrite it to “make rollback work.”
