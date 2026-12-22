# AeroVerse startup and handoff protocol

You are picking up engineering work on AeroVerse in `E:\Python\AeroVerse\aeroverse`.
AeroVerse is an offline-first cabin companion: nearby and persistent encrypted rooms, a fail-closed radio policy, flight context, and offline packs. India is the primary market. No communication path is safety-critical. Crew instructions prevail. The app must not be built or described as a general mesh or protest tool.

The MVP target date is 23 December 2026. Check the active request against `vault/00_PRD.md` before choosing work. The Master PRD text was not in `aeroverse_project.zip`. Do not invent missing acceptance wording and then treat it as the Master PRD.

Follow this protocol in strict order before modifying a single line of code.

### STEP 1: MANDATORY FULL STARTUP READ (DO NOT SKIP)
Before proposing plans or writing code, read ALL of the following files in full:
1. `README.md` and `AGENTS.md`
2. `vault/00_PRD.md` (living PRD, MVP cutoff, acceptance criteria that are actually sourced)
3. `vault/04_ARCHITECTURE.md` (product shape, crates, domain modules, milestones)
4. `vault/01_CONTEXT.md` (live engineering state, invariants, verification evidence)
5. `vault/02_TASKS.md` (task ledger with dependency chain and verification levels)
6. `vault/03_HANDOFF.md` (active handoff baton from the previous session or agent)
7. `vault/05_CONTRACTS.md` (types and wire formats; overrides architecture where they differ)
8. `docs/REGIONAL_COMPLIANCE.md` before any radio, discovery, transport, or store-and-forward change

Also inspect the actual repository state left by previous sessions, agents, or tools:
- If Git metadata exists, run `git status --short` and `git log -n 10 --stat`. A checkout without Git metadata can still be audited by reading the files and running the checks. On 14 December 2026 this tree had no `.git` directory.
- Toolchains observed on 14 December 2026: `rustc` 1.100.1, `cargo` 1.100.1, system `python` 3.13.13, `ruff` 0.15.20, Flutter 3.47.2, Dart 3.13.2. There is no `.venv`. Prefer a project `.venv\Scripts\python.exe` once one exists.
- Run the checks that match the current tree:
```powershell
cargo test --offline --manifest-path crates\mls_core\Cargo.toml
python -m pytest -v tests
python -m ruff check packages tests
```
- When `apps/mobile` exists, also run `flutter analyze` and `flutter test` from that directory. Do not claim a Flutter gate passed before that directory exists.

### STEP 2: PREVIOUS-WORK AUDIT (FINISH HALF-BAKED OR INCOMPLETE WORK FIRST)
Before starting ANY new task in the plan, session, batch, or wave, audit everything done so far:
1. Check every task marked with incomplete evidence in `vault/02_TASKS.md` and every module touched in the previous session.
2. Know the completion levels: unit (transform tested directly), wired (exercised by the real caller in this repo: Rust API, Python function used by a test, or Flutter widget test), verified (driven by the actual caller with named evidence: `cargo test` case, pytest, or Flutter test that exercises the user-visible path). Do not treat a unit-tested task as a finished feature. Do not treat a print statement as a test.
3. Cross-check tasks against `crates/mls_core/`, `packages/domain/`, `tests/`, `apps/` if present, and `docs/REGIONAL_COMPLIANCE.md`.
4. Look specifically for half-baked or incomplete work:
   - Unfinished tasks or partial refactors
   - Placeholder comments (`TODO`, `FIXME`, `XXX`, `HACK`), stub bodies (`pass`, `...`, `NotImplementedError`), print-only tests, or mocked production crypto on a non-test path
   - Unwired modules, missing Flutter screens, missing exports, or policy branches that allow an uncertain transport
   - Failing tests, missing failure-path or edge-case tests, compiler warnings in touched crates, or ruff lint errors
   - Drift between actual code and `vault/01_CONTEXT.md`, `vault/02_TASKS.md`, or `vault/03_HANDOFF.md`
   - Handoff exceeding 1,200 tokens
   - Hygiene violations: em dashes, icons, emojis, AI slop
   - Radio paths that enable, switch, or probe a radio without explicit user confirmation
   - Drafts dropped when a send is denied
   - Position fixes invented and labeled as observed
5. Re-read `docs/REGIONAL_COMPLIANCE.md` against `crates/mls_core/src/compliance.rs`. Fail closed on uncertainty. India is the primary market. Encryption on amateur radio is out of scope. Stranger forwarding and child stranger discovery stay denied.

HARD RULE: If ANY prior feature, task, integration wire, test, or lint gate is half-baked or incomplete, COMPLETE AND VERIFY IT 100% END-TO-END FIRST. Do NOT move on to the next task, batch, or wave until all prior work is complete, clean, and passing all checks.

### STEP 3: PROCEED TO THE NEXT FEATURE, BATCH, OR WAVE
Once the audit confirms zero half-baked or incomplete work remains:
1. Select the next ready task whose dependencies are verified, or the task explicitly requested by the user. Read its requirement IDs and the data contracts in `vault/05_CONTRACTS.md`.
2. Read the exact living PRD requirements, any decisions in `vault/04_ARCHITECTURE.md`, and acceptance criteria for that feature before coding. If a C01-C30 line is marked unspecified, stop that line and record the gap. Do not fill it with guessed wording.
3. Build the ENTIRE feature end-to-end in full depth and detail:
   - Data models, crypto boundaries, policy, persistence, Flutter wiring, and error handling
   - Defensive handling for denied radio, frozen membership, stale epoch, empty packs, corrupt ciphertext, full disk, duplicate queue submits, and Windows paths
   - Unit, integration, failure-path, and edge-case tests
   - Zero gaps on the paths the feature claims to support
4. The prototype is local and offline-first. Production OpenMLS, app-store release, and carrier certification are separate decisions. Do not claim them from a logic test. Preserve the distinction among observed position, estimated position, and unknown.

### STEP 4: NON-NEGOTIABLE CORE RULES
- NEVER leave any feature half-baked, stubbed, partially wired, or deferred inside the active task.
- ZERO AI slop (no filler prose, generic boilerplate, fluff, or superficial scaffolding).
- ZERO em dashes anywhere in code, comments, docstrings, CLI output, UI copy, docs, commit messages, or vault files. Use commas, colons, semicolons, parentheses, or plain hyphens (`-`).
- ZERO icons or emojis anywhere in code, CLI output, logs, UI, docs, or commit messages.
- ZERO hallucinations: verify every API, crate version, CLI flag, package name, file path, and test result directly. Never claim "should work" without running and observing real command output.
- Fail closed on radio policy. Never automatically enable, switch, or probe radios.
- User confirmation of carrier permission is required before scan or transmit. Crew stop disables discovery and sessions and keeps encrypted drafts.
- No stranger mesh forwarding. No stranger discovery involving a child. Unknown age fails closed for stranger discovery.
- No safety-critical messaging. Do not invent GNSS fixes or aircraft telemetry.

### STEP 5: MANDATORY VERIFICATION AND ATOMIC HANDOFF GATE
Before marking any task done or ending your session:

1. Run the checks that apply to the tree you touched:
```powershell
cargo test --offline --manifest-path crates\mls_core\Cargo.toml
python -m pytest -v tests
python -m ruff check packages tests
```
Add `flutter analyze` and `flutter test` in `apps/mobile` when that app exists.

2. For a Flutter or radio-policy UI change, exercise the consent, deny, and draft-retention path in a widget test or on a device. A single screenshot is not verification.

3. Verify the relevant tests passed and record warning counts. Do not hide warnings by weakening lints.

4. Mark a task done only at the verified level: a named test drives the real caller, and the evidence line names that test and the command output.

5. Synchronize `vault/01_CONTEXT.md`, `vault/02_TASKS.md`, and `vault/03_HANDOFF.md` with directly observed evidence. Keep the handoff under 1,200 tokens. Write concrete evidence, open issues, and the next callable check. Update `vault/00_PRD.md` when scope, acceptance criteria, or the MVP cutoff changes.

6. If context or quota limits interrupt work mid-feature, leave exact remaining steps in `vault/03_HANDOFF.md` and NEVER mark the task done.

7. If a check cannot run, record the concrete blocker and remaining work in the handoff. Capture both success and failure results. State which MVP slices remain unbuilt. The MVP date is 23 December 2026.
