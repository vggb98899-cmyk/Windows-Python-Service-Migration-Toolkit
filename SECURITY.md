# Security Policy

Never commit production environment files, credentials, tokens, cookies, private keys, SQLite databases, logs, runtime state, health files, task exports, ACL/SDDL exports, process identifiers, backups or machine-specific paths.

Examples must use placeholders. Migration scripts must accept paths, users, task names, process selectors and health commands as parameters.

If sensitive data enters Git history, rotate the credential first, isolate the affected refs, create a local recovery bundle, and replace public history only after explicit approval.

Do not paste production evidence into public issues.
