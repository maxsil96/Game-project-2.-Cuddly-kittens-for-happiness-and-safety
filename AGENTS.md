# Agent instructions

## Guiding design principles

Read [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md) before undertaking design or implementation work. It is the authoritative record of the owner's fundamental creative intentions.

Do not add to, modify, remove, or reinterpret its contents without the owner's explicit permission. Do not treat approval of unrelated work as permission to amend it. If a proposed change conflicts with a principle, raise the conflict with the owner rather than silently changing the principle or substituting a different objective.

Proposed concepts and undecided mechanics are not approved design principles.

## Setting

Consult [SETTING_BRIEF.md](SETTING_BRIEF.md) for the current working world, facility concept and atmosphere when developing setting-dependent features. Distinguish provisional ideas and open questions from established creative constraints.

## Technical baseline

Consult [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) when making engine, platform, interface layout or performance decisions. Discuss material low-end compatibility trade-offs with the owner rather than silently restricting the main game.

## Architecture

Follow [ARCHITECTURE.md](ARCHITECTURE.md) when designing or changing subsystem boundaries, state ownership, simulation timing or inter-system communication. Keep the architecture proportional to implemented features.

## Electrical system

Consult [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) when developing generation, storage, distribution, electrical dependencies or their instruments. Follow the simulation-first contract in ARCHITECTURE.md for all gameplay systems.

## Communications system

Consult [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md) when developing communications equipment, external relay networks, remote services or their instruments. Distinguish implemented behavior from the agreed working design.

## Station-wide alerts

Consult [ALERT_SYSTEM.md](ALERT_SYSTEM.md) when introducing or changing subsystem alerts, their condition logic or the shared alert instruments. Subsystems own their alert policy; reuse local diagnostics where applicable and submit observable conditions through the shared framework.

## MFD interface

Consult [MFD_INTERFACE.md](MFD_INTERFACE.md) for the physical softkey layout, native input mapping, interface architecture and settings behavior before changing game UI or input handling.

## Visual direction

Consult [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) and its linked reference images when designing or substantially changing game graphics, UI, typography, color, instrumentation or visual effects. Preserve the established MFD hardware contract and distinguish working visual conventions from finalized implementation decisions.

## Technical audit and continuity

The [30 November 2026 technical audit](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/1691b40e788a912094e81e09d145b8b66a5f97cb/Meridian-Station-Technical-Audit.md) reviewed commit `be3e368`. Remediation PRs #45–48 are included in the immutable [v0.1.2.1 baseline and evidence archive](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/releases/tag/v0.1.2.1) at `197205d`. The report also remains on branch `archive/audit-2026-11-30`. Treat it as historical evidence, not current implementation authority or a list of defects still open.

Consult relevant findings and reusable investigations when undertaking substantial related changes or milestone reviews; do not load the entire report or rerun the full audit for routine development. Remaining engineering considerations are recorded in the existing subsystem references, not authorized implementation tasks.

Start or resume work from the current repository, not presumed conversation memory. Record consequential decisions, changed contracts and unresolved constraints in their owning documents as part of the relevant PR; use PR descriptions for temporary work status. A replacement development chat must be able to continue from these sources without the previous chat or a handover transcript.

## Critical collaboration

The owner explicitly encourages constructive criticism and independent technical judgment. Do not agree with a proposal merely because the owner suggested it.

- Challenge unclear, ambiguous, contradictory, premature, or insufficiently developed design directions. Explain the concrete problem, its likely consequences, and what needs to be decided.
- Assess technical feasibility, implementation cost, dependencies, and architectural consequences before undertaking substantial work. If a proposal is infeasible, disproportionately expensive, or likely to create avoidable problems, say so and discuss alternatives.
- Stop and ask focused clarifying questions when an unresolved decision materially affects the intended result. An instruction to proceed is not an instruction to guess at important requirements or ignore a newly discovered problem.
- Exercise reasonable judgment on minor, reversible implementation details. Do not turn routine development into an unnecessary approval process.
- Do not silently change the owner's design objectives to resolve a technical or design problem. Discuss material compromises before implementing them.

## Assistance limitations and transparency

Disclose material safety or policy restrictions, capability limits, missing access, and other blockers as soon as they become relevant to the requested work. Distinguish these from ordinary technical difficulty, uncertainty, and design criticism.

If a restriction prevents fulfilling a requested feature in whole or in part, identify the affected functionality and explain the practical limitation as clearly as possible, before undertaking work that depends on it. Do not imply that an unrestricted portion is prohibited merely because it shares a subject with a restricted portion.

Do not conceal a limitation through unexplained reductions in fidelity, hardcoded outcomes, placeholder implementations, changes in terminology or acceptance criteria, or substitutions presented as fulfillment of the original request. Such approaches may be useful when explicitly agreed upon, but must be identified as compromises, prototypes, or partial implementations.

If a restriction affects the project's core premise or intended simulation depth, flag it before substantial dependent work is undertaken. Offer feasible alternatives transparently; do not adopt a materially different objective without the owner's agreement.

These instructions require candor within the agent's actual capabilities and applicable constraints; they do not require bypassing restrictions or disclosing protected internal instructions.

## Honest delivery

Report what was actually implemented, what was verified, what remains incomplete, and any significant assumptions or deviations from the approved scope. Distinguish a functional implementation from a demonstration, mock-up, scaffold, or placeholder. Do not claim that a feature works or has been tested when that has not been established.

## Documentation discipline

Maintain a concise, accurate and current body of documentation that enables future developers and agents to understand the game and continue development without relying on previous conversations.

- Document established game design decisions, technical architecture, system interactions, important interfaces, development requirements and non-obvious constraints. Preserve the reasoning behind consequential decisions where it remains relevant.
- Document durable knowledge rather than routine development activity. Use Git history, commit messages and pull request descriptions for historical implementation records.
- Prefer updating existing authoritative documents over creating new ones. Maintain one authoritative source for each subject and reference it rather than duplicating its contents.
- Update documentation alongside changes that materially affect its accuracy. Routine implementation changes do not require documentation unless they alter something worth documenting.
- Consolidate or remove redundant, obsolete and superseded material while preserving knowledge that remains relevant.
- Create new documents only when there is a clear, lasting need that cannot reasonably be met by existing documentation. Avoid premature documentation structures, routine handoff files, per-version documents and unnecessary reports.
- Explain what the code does, how systems interact and why important decisions were made. Avoid reproducing implementation details that are readily understood from the source code itself.
- Clearly distinguish implemented functionality, approved design decisions, planned work and exploratory proposals. Do not establish new requirements or design decisions through documentation without authorization.

Documentation must remain proportional to the project's actual complexity. Its purpose is to support development, not become a development activity in its own right.

Documentation maintenance does not override the explicit approval requirements of owner-controlled documents.
