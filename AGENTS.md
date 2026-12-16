# Agent instructions

## Guiding design principles

Read [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md) before undertaking design or implementation work. It is the authoritative record of the owner's fundamental creative intentions.

Do not add to, modify, remove, or reinterpret its contents without the owner's explicit permission. Do not treat approval of unrelated work as permission to amend it. If a proposed change conflicts with a principle, raise the conflict with the owner rather than silently changing the principle or substituting a different objective.

Proposed concepts and undecided mechanics are not approved design principles.

## Setting

Consult [SETTING_BRIEF.md](SETTING_BRIEF.md) for the current working world, facility concept and atmosphere when developing setting-dependent features. Distinguish provisional ideas and open questions from established creative constraints.

## Technical baseline

Consult [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) when making engine, platform, interface layout or performance decisions. Discuss material low-end compatibility trade-offs with the owner rather than silently restricting the main game.

Consult [historical audit evidence](TECHNICAL_BASELINE.md#historical-audit-evidence) selectively for substantial related changes and milestone reviews. The linked report and immutable release are historical evidence, not current requirements or authorization to implement deferred findings. Do not load or rerun the full audit for routine work.

## Architecture

Follow [ARCHITECTURE.md](ARCHITECTURE.md) when designing or changing subsystem boundaries, state ownership, simulation timing or inter-system communication. Keep the architecture proportional to implemented features.

Before implementing a new or substantially revised simulation model, establish its authoritative state, advancement strategy, time resolution, dependency and transition boundaries, observation cadence, persistence and verification requirements under the [simulation development contract](ARCHITECTURE.md#simulation-development-contract). Choose computationally proportionate methods from the outset; do not defer clearly avoidable expensive recurring work to a later optimization pass. Design for prolonged unattended advancement as well as interactive operation, considering cumulative cost and blocking latency against the [shared suspension performance objective](TECHNICAL_BASELINE.md#low-end-support-and-development-priorities). Fixed-step, periodic, analytical, scheduled and conditional approaches are all acceptable when justified by the model. Record consequential decisions in the owning specification, integrate through the existing station coordinator, and verify behavior and relevant cost using the [development verification guidance](ARCHITECTURE.md#simulation-verification-contract) and [profiler](TECHNICAL_BASELINE.md#simulation-profiler). Keep the work proportional; no mandatory shared hybrid framework, duplicate reference implementation or extensive benchmark campaign for a small feature.

Before implementing a new or substantially revised instrument or complex graphical feature, follow the [presentation development contract](ARCHITECTURE.md#presentation-development-contract). Read the [rendering engineering guide](docs/engineering/RENDERING_GUIDE.md) before choosing the presentation structure for substantial custom work. For a dense instrument or substantial redesign, read the [retained backing playbook — fast path and authoring/API contract](docs/engineering/RETAINED_BACKING_INTEGRATION.md#1-fast-path-for-feature-development) **before authoring the native painter**: plan costly stable artwork and independent live stages in actual paint order, implement native once, reuse the existing application-owned optional backing when eligible and worthwhile. Preserve native input, simulation, fallback and accepted banks. Do not rebuild the helper, rerun the research matrix, expand target activation without approval, or require backing on inexpensive pages. Establish expected workload (including future density and simultaneous changes), authoritative readings, natural authored sections, visible dependencies and update cadence, resource ownership/lifetime, fidelity and proportional verification from inception. Include these decisions in the feature plan or owning specification where consequential, not a separate mandatory report. Avoid known unnecessary recurring work in the first implementation. Prefer simple native controls/drawing and reuse suitable existing presentation utilities; do not make experimental renderer modes, a universal rendering framework or extensive benchmarks mandatory for small features. Verify consequential changes using [graphical performance comparisons](TECHNICAL_BASELINE.md#graphical-performance-comparisons), the MFD contract and actual target hardware where material. Keep simulation and presentation authority separate. Consult the [rendering investigation findings](TECHNICAL_BASELINE.md#rendering-investigation-findings) selectively when optimizing an existing instrument or selecting a rendering technique; they are evidence and limitations, not a requirement to reproduce the experimental modes or benchmark campaign. Use the guide's research index to consult the preserved historical investigation only when needed; old experiment plans are not current instructions.

### Offline baking — owner-directed development policy

**Owner-approved rendering priority (PR #101, after P7):** efficient authoritative native rendering first; existing optional runtime backing for eligible costly and infrequently changing artwork; selective offline baking near production for worthwhile additional benefit. Design stable/live boundaries and native fallback from inception. Baking is not automatic. Preserve accepted banks and their identity/fidelity obligations; do not change B/P defaults, expand targets, retire assets or mandate retrofits.

- Before selecting a new bank, use the [bake decision rules](docs/engineering/OFFLINE_BAKING_GUIDE.md#when-and-what-to-bake). Compare incremental benefit in the intended runtime path, with other accepted banks fixed; consider direct fallback/unsupported targets, frame intervals/tails, entry and miss costs, fidelity, memory and maintenance. No compulsory four-way experiment or universal percentage threshold. [P7 COMMS evidence](docs/engineering/RETAINED_BACKING_INTEGRATION.md#p7--incremental-value-of-comms-offline-banks) demonstrates the methods are complementary.
- **Once a bank is selected, routine baking is production work, not a research project.** Read the [mandatory bank workflow and escalation rules](docs/engineering/OFFLINE_BAKING_GUIDE.md#fast-path-after-the-pilots--screen-certify-once-integrate-the-same-adapter), then consult only relevant [implementation and command references](docs/engineering/OFFLINE_BAKING_GUIDE.md#contents).
- For selected familiar, stable artwork with credible incremental benefit, reuse the nearest proven capture/replay/profile and existing runner: bake, verify the result, compare performance, decide whether to retain, enable and check the actual production path. Proceed directly when the approach and likely benefit are established; a separate feasibility campaign is not mandatory. Screen uncertain or already-batched candidates briefly before expensive generation. Keep native input, dynamic foreground, source painters, exact fidelity and fail-closed fallback. Stop or leave native if the marginal gain is not worth the cost.
- Request additional tests only for a material acceptance requirement, consequential risk or concrete blocker in the approved task, where the outcome can change the next action. Nonblocking curiosity is not sufficient. Reuse valid evidence and diagnostics, check relevant compilation/headless correctness, and combine independent required stages into one invocation where practical. Do not invent a separate benchmark, test scene, test of a test, report format, framework or approval checkpoint when an existing one answers the question. Do not ask the owner to repeat successful unchanged stages; give the remaining command after interruption. Never silently skip a required changed-input gate.
- Escalate only for a concrete blocker, genuinely new technique, or material uncertainty. Use the existing failure decision guide, inspect evidence, and run a bounded diagnostic that distinguishes plausible causes; return to the routine workflow once resolved. After two unsuccessful owner-run corrections for the same unresolved mechanism, stop speculative patches, review the evidence and state the blocker and a discriminating next experiment or recommend native/defer. Do not turn tooling improvement into a parallel research campaign. Research is appropriate when necessary, not the default.
- Keep design iteration native, reuse the shared P/CONFIG policy and existing exact target, identity, import, first/settled and coverage checks; unsupported targets stay native. Prepare the final production-compatible replay, fallback and source/export identity wiring before permanent capture, keeping ordinary activation disabled until acceptance. Reuse that adapter for verification, timing and production instead of rewriting it afterward. Keep scope proportional and stop after the requested acceptance; historical experiments and documented tooling backlog are not mandatory work. Additional targets, packaging, investigations or refactors are separate when not required for the current goal.

- When changing shared UI orchestration (especially `ui/main.gd`), check the [bake source dependency boundaries and deferred isolation improvement](docs/engineering/OFFLINE_BAKING_GUIDE.md#source-fingerprints-and-exports). Unrelated controller edits have invalidated entire accepted banks before (PR #98). Prefer separating artwork/layout-relevant code from general orchestration when working on those boundaries; retain fail-closed fingerprints and the production inventory CI gate. Do not remove dependencies or automatically refresh stale hashes to make CI green. The broader separation is a future improvement, not a mandatory refactor for every PR.

These rules govern the selection and implementation of rendering optimizations; they do not authorize bypassing correctness, changing accepted visuals or installed-bank/target policies, merging PRs or claiming hardware evidence that does not exist.

For comparative graphical performance work requiring repeated owner-run captures, **prefer the [automated Windows benchmark runner](docs/engineering/RENDERING_GUIDE.md#automated-windows-graphical-comparison-preferred-workflow)** over manual branch switching, repeated editor launches or external tracing. Reuse its detached-worktree, matched-fixture, automatic report and optional CPU/GPU sampling approach; adapt the workload and pin appropriate comparison revisions when needed (use the explicit shared-shell tier or historical COMMS modes; not a universal arbitrary-scene benchmark). Give the owner a single invocation whenever practical, preserve their checkout/preferences and avoid unnecessary tools, setup and manual work. Follow the [shortest useful comparison workflow](docs/engineering/RENDERING_GUIDE.md#shortest-useful-comparison-workflow): reuse existing baseline/isolation evidence; use a short matched pair for each material candidate, with only cases that can change the decision and a repeat control where useful. Do not rerun the full isolation matrix after every change, or require another owner run for nonblocking curiosity. Keep representative active/accelerated and affected interaction cases, exact fixture/coverage validation and meaningful fidelity checks. Inspect counters and tails as well as FPS; compare close or anomalous results only when the retention decision depends on them. Reserve broad coverage for final acceptance, substantial workload changes or a newly identified bottleneck. Use existing scoped CPU profiling when live tails persist despite faster frozen rendering; no speculative model changes or hardware thresholds. Reuse existing scenes and runners rather than duplicate infrastructure; see [shared-shell benchmark tiers](docs/engineering/RENDERING_GUIDE.md#shared-shell-comparison-pr-87) and [bank-local comparisons](docs/engineering/OFFLINE_BAKING_GUIDE.md#verification-and-measurement). Hosted CI validates tooling/correctness, not target GPU performance. Use existing simple captures for isolated one-off questions; escalate to ETW only for a specific unresolved attribution question with owner agreement. Do not configure a personal machine as a self-hosted runner for this public repository.

## Electrical system

Consult [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) when developing generation, storage, distribution, electrical dependencies or their instruments. Follow the simulation-first contract in ARCHITECTURE.md for all gameplay systems.

## Communications system

Consult [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md) when developing communications equipment, external relay networks, remote services or their instruments. Distinguish implemented behavior from the agreed working design.

## Data system

Consult [DATA_SYSTEM.md](DATA_SYSTEM.md) when developing local content, virtual files, information acquisition/processing or the DATA instrument. Distinguish agreed design from implemented behavior; follow the existing simulation and ownership contracts.

## Weather and environmental events

Consult [WEATHER_SYSTEM.md](WEATHER_SYSTEM.md) when developing regional weather, meteorological observations/forecasts, environmental event scheduling or their consequences. The document owns the agreed deterministic travel/hold/dissipation design and distinguishes actual exposure from received forecasts. Follow the existing station coordinator and the COMMS/DATA ownership links; do not infer unapproved physical effects or expose hidden event truth.

## Logistics and resource philosophy

Consult [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md) for the station-wide replenishable-resource policy, [warehouse](LOGISTICS_SYSTEM.md#warehouse-equipment-and-operational-composition), [reclamation](LOGISTICS_SYSTEM.md#reclamation-simulation-contract), [fleet and servicing](LOGISTICS_SYSTEM.md#shared-servicing-integration), [material custody and recovery](LOGISTICS_SYSTEM.md#material-dependent-servicing-implementation), and [operator instruments](LOGISTICS_SYSTEM.md#operator-instruments-and-development-scope). Preserve equipment-owned condition/coverage and actual work, shared fleet and owner-specific stock/capacity, received evidence, coherent interval power and reciprocal restore validation. Extend real equipment integration incrementally; don't revive the single-order model or add speculative schedulers, inventory systems or recovery guarantees. Follow the [material servicing acceptance](LOGISTICS_SYSTEM.md#material-servicing-acceptance) and [deferred decisions](LOGISTICS_SYSTEM.md#deferred-decisions) rather than historical implementation stages.

## Station-wide alerts

Consult [ALERT_SYSTEM.md](ALERT_SYSTEM.md) when introducing or changing subsystem alerts, their condition logic or the shared alert instruments. Subsystems own their alert policy; reuse local diagnostics where applicable and submit observable conditions through the shared framework.

## MFD interface

Consult [MFD_INTERFACE.md](MFD_INTERFACE.md) for the physical softkey layout, native input mapping, interface architecture and settings behavior before changing game UI or input handling. Consult [MAINTENANCE_INTERFACE.md](MAINTENANCE_INTERFACE.md) when developing equipment selection, the maintenance-mode schematic layer, component information popups or equipment-facing inspection and repair controls.

## Visual direction

Consult [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) and its linked reference images when designing or substantially changing game graphics, UI, typography, color, instrumentation or visual effects. Preserve the established MFD hardware contract and distinguish working visual conventions from finalized implementation decisions.

For standalone editable SVG asset work, follow the [SVG illustration workshop contract](VISUAL_DIRECTION.md#standalone-svg-illustration-workshops), including concept creation, comparison presentation, source preservation and verification.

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

## GitHub operational resilience

A single failed operation does not establish that GitHub access is unavailable.

- Before declaring access unavailable, inspect available connector capabilities and attempt a lightweight repository read. Distinguish local execution limitations from authenticated connector access.
- Distinguish transient service failures, authentication, authorization, rate limits, payload restrictions and repository conflicts.
- Recover from transient failures autonomously through reasonable, bounded retries or alternative authorized operations. Respect rate limits, authorization requirements and existing development approval boundaries.
- After an ambiguous write failure, verify remote state before retrying. Preserve intervening changes and avoid duplicate operations.
- Keep requests and write payloads proportionate. Resume interrupted work from the last verified state.
- If recovery fails, report the specific error, attempted recovery and outstanding work. Request owner intervention only when necessary.

Do not require the owner to reprompt merely to retry a recoverable failure.

## Honest delivery

Report what was actually implemented, what was verified, what remains incomplete, and any significant assumptions or deviations from the approved scope. Distinguish a functional implementation from a demonstration, mock-up, scaffold, or placeholder. Do not claim that a feature works or has been tested when that has not been established.

## Documentation discipline

Maintain concise, accurate and current documentation so development can resume from the repository without previous conversations or handover transcripts. Start or resume work from current code, tests and relevant authoritative documents, not presumed conversation memory.

- Document established game design decisions, technical architecture, system interactions, important interfaces, development requirements and non-obvious constraints. Preserve the reasoning behind consequential decisions where it remains relevant.
- Document durable knowledge rather than routine development activity. Use Git history, commit messages and pull request descriptions for historical implementation records and temporary work status.
- Prefer updating existing authoritative documents over creating new ones. Maintain one authoritative source for each subject and reference it rather than duplicating its contents.
- Record consequential decisions, changed contracts and unresolved constraints in their owning documents alongside the relevant PR. Routine implementation changes do not require documentation unless they alter something worth documenting.
- Consolidate or remove redundant, obsolete and superseded material while preserving knowledge that remains relevant.
- Create new documents only when there is a clear, lasting need that cannot reasonably be met by existing documentation. Avoid premature documentation structures, routine handoff files, per-version documents and unnecessary reports.
- Explain what the code does, how systems interact and why important decisions were made. Avoid reproducing implementation details that are readily understood from the source code itself.
- Clearly distinguish implemented functionality, approved design decisions, planned work and exploratory proposals. Do not establish new requirements or design decisions through documentation without authorization.

Documentation must remain proportional to the project's actual complexity. Its purpose is to support development, not become a development activity in its own right.

Documentation maintenance does not override the explicit approval requirements of owner-controlled documents.
