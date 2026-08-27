# Sanitized case study: FBA shipment synchronization service

This case study describes a real Windows production migration without exposing company identity, internal numbering, accounts, credentials or machine paths.

The service used separate `dev`, `prod` and `state` directories. Production ran from a clean linked Git worktree with its own virtual environment. A scheduled task launched a long-running Python worker that maintained a Feishu WebSocket listener. The unique state directory contained three SQLite databases, configuration, audit logs, runtime health and backups. A second scheduled task synchronized observability records.

The migration consolidated the directories below one service root while preserving:

- exactly one worker, listener and WebSocket connection;
- a single writable state directory;
- SQLite hashes and integrity checks;
- environment-file hash and ACL;
- linked-worktree consistency;
- scheduled startup and bounded recovery;
- health, deep health and observability checks;
- a complete rollback path.

No live workflow was executed as migration acceptance. The service was validated through preflight, health, process, network and integrity gates.
