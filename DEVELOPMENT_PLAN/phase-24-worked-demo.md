# Phase 24 — The worked demo

**Status**: Active
**Depends on**: Phase 16 (provider, cluster, and guest lifecycle foundations), Phase 17 (proof-complete
recursive lifecycle command), Phase 22 (service-runtime activation and `service run` semantics), Phase 23
(base image publication and the opportunistic warm store)
**Substrates**: linux-cpu
**Gate**: demo source style checks under § R, `cabal build all` and `cabal test hostbootstrap-demo-test`
from `demo/`, the complete host static gate (§ JJ), and live
`hostbootstrap run -- project up`, `hostbootstrap run -- project down`,
`hostbootstrap run -- project destroy`, and `hostbootstrap run -- test run --gate worked-demo all` reporting every required case passed
inside the universal `linux-cpu` realization on one supported outer host
Also validate the independently selected demo docs and code gate, generated-output hygiene, approved mutation and full browser journey receipts after test init.
**Gate kind**: deferred
**Gate evidence**: 2026-12-22 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0, Docker 29.10.1) and the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, 10 vCPUs, 31 GiB, nested KVM, Incus, Docker 29.1.3, published cpu amd64 base sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08) ; `cabal build all` and `cabal test hostbootstrap-demo-test` from `demo/` (407 of 407 in 26.53 s), `cabal test all` from guest `core/` (6,344 of 6,344 in 3,991.91 s) and from guest `demo/` at the soft open-file limit 1,024, `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all` (463 tests) from the guest repository root, and on the guest `hostbootstrap run -- project up` (2 h 3 min), `hostbootstrap run -- project down` (25 s), `hostbootstrap run -- project destroy` (51 s) and `hostbootstrap run -- test run --gate worked-demo all` reporting 10 of 10 passed in 7 h 33 min, after which no demo VM, container or Kind cluster remained ; pass ; covers 7ba10d6ef579a81f84929fa7ea3e89b87017b56ca38fd43005046f2faa6f00e1
**Evidence covers**: `quality/scopes/24.yaml` `.dockerignore` `.hlint.yaml` `core/cabal.project` `core/hostbootstrap-core/app` `core/hostbootstrap-core/dhall` `core/hostbootstrap-core/hostbootstrap-core.cabal` `core/hostbootstrap-core/internal` `core/hostbootstrap-core/provider-live` `core/hostbootstrap-core/src` `core/hostbootstrap-core/test` `demo/AGENTS.md` `demo/CLAUDE.md` `demo/DEVELOPMENT_PLAN/00-overview.md` `demo/DEVELOPMENT_PLAN/development_plan_standards.md` `demo/DEVELOPMENT_PLAN/system-components.md` `demo/README.md` `demo/app` `demo/cabal.project` `demo/chart` `demo/docker` `demo/documents` `demo/hostbootstrap-demo.cabal` `demo/kind.yaml` `demo/nvkind-in-cluster.yaml` `demo/playwright/package.json` `demo/playwright/playwright.config.ts` `demo/playwright/routed.ts` `demo/playwright/tests` `demo/quality` `demo/src` `demo/test` `demo/web/spago.yaml` `demo/web/src/Main.purs` `demo/web/src/index.js` `fourmolu.yaml` `hostbootstrap` `pyproject.toml` `quality/policy/readability.json` `tests`

> **Purpose**: Be the real consumer that proves the library composes — a complete application with its own
> plan, config vocabulary, test component, and service variants.

## Phase Objective

Everything below this phase is a library. This phase is the consumer that exercises it end to end: a
scope-polymorphic plan instantiated separately for production and for each harness run, a web application with
a real cluster, an in-cluster registry backed by object storage, an accelerator daemon, and a five-case test
matrix generated from decoded configuration.

It is also where the universal-realization contract becomes live: the host-native binary must establish
native Linux, Lima/Colima, or WSL2 as appropriate and re-enter this same project in `linux-cpu`; a native
macOS or Windows execution of the commands is not equivalent. The worked demo owns its source style,
warning-clean build, and consumer assertions. Its derived build uses the published base and invokes
the demo's `check-code` inside the image. The base publisher has its own compatibility consumer.
Sprints 24.30 and 24.41 are the worked-demo Production and Harness live confirmations of the
host-static recursive lifecycle command completed by Phase 17. The
[code-check doctrine](../documents/engineering/code_check_doctrine.md) defines the checks by owner.

Windows-only code and live Windows observation belong to the
[Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md) under the one-machine rule (§ II), so every
sprint of this phase is built, tested, and confirmed on the one machine that runs the phase gate.

## Sprints

### Sprint 24.1: The demo plan and config vocabulary [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/test/CommandsSpec.hs`, `demo/test/ConfigSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

One scope-polymorphic plan the demo instantiates per scope.

#### Deliverables

- The demo declares its own config vocabulary and step fragments, finalized into one `StepPlan`; it adds no
  verb of its own.
- The plan is scope-polymorphic and is instantiated separately for `Production` and for each harness run, so a
  test run's cluster and data root derive from its run identity while host ports are selected only by the
  runtime-owned exposure operation.
- The demo's chain runs on the core interpreter; there is no demo-local deploy interpreter.
- The pulled rolling base is consumed `FROM` the published tag, and the in-Dockerfile `check-code` stage runs
  the container gate.
- The decoded config, finalized plan, and generated test vocabulary remain one coherent demo-owned assembly;
  no hidden environment or command-line term changes its topology.
- Production and Harness Dhall contain stable application/Service ports only. There is no field, default,
  derived run hash, or numeric convention for a provider-/host-local port; service identity and internal target
  are the complete exposure intent available before effects.
- The refined config values (`Quantity`, `HaReplicas`, `Port`, `TimeoutSeconds`, `Resources`) are reachable
  only through their smart producers: `Config.hs` exports read-only getter functions, never record field labels,
  so record update cannot bypass `mkQuantity`, `mkHaReplicas`, `mkPort`, `mkTimeoutSeconds`, or `mkResources`.
- The chain selector refuses an invalid retained topology or an unsupported nested route as a typed plan
  refusal, never a lazy `error`.

#### Validation

`CommandsSpec` covers the plan shape, both scope instantiations, and the config vocabulary. `ConfigSpec` and a
source guard prove generated/example Dhall has no host-port field and no Haskell default or run-derived host
number feeds plan construction. The container gate runs on every image build. Dated evidence, 2026-08-23:
Production and Harness config/plan projection retains only the four semantic service/internal-target
declarations, and the complete demo gate passed 142/142 under `--ghc-options=-Werror`.

Closure requires these cases in `cabal test hostbootstrap-demo-test` from `demo/`, then the demo host-static gate:
the compile-fail fixture and the `ConfigSpec` and `CommandsSpec` cases named under Remaining Work.

On 2026-12-07 `Config.hs` exports `quantityText`, `haReplicasNat`, `timeoutSecondsNat`, `cpu`, `memory`, and `storage`
as plain getter functions: `Quantity`, `HaReplicas`, and `TimeoutSeconds` are newtypes over their payload with no field
label, and `Resources` keeps its fields private (`resourcesCpu`, `resourcesMemory`, `resourcesStorage`) behind a
`ToDhall` instance whose field modifier keeps the Dhall schema `{ cpu, memory, storage }`. `ConfigSpec` "no refined
config value can be updated through a field label" compiles four fixtures under `demo/test/compile-fail/` through
`cabal exec` with `-fno-code` and asserts each fails with `Not in scope: record field` naming its label. (The Remaining
Work named a portNat label; no such label exists, because `Port` is core's type read through `portNumber`.) The
malformed-config case catches the Dhall `TypeError` and asserts its text names `resources`; `assertDecodeFails`
catches `ExtractErrors` only and takes each refinement's own text; the web and accelerator service configs have positive
decodes; the summary case asserts the project and the `cpu=6 memory=10GiB storage=80GiB` budget. `demoChainFor` returns
`Either String [Step]`, and two `CommandsSpec` cases assert the invalid-topology and no-provider-route refusals. The
Haddocks name `demoAssemble`, drop the selectable-suites claim, and sit on their own declarations. `ConfigSpec` passed
45 of 45 and the two `CommandsSpec` cases passed; the complete demo suite runs once at the end of this phase's pass.

#### Remaining Work

None.

### Sprint 24.1a: The demo suite establishes UTF-8 before running [Done]

**Status**: Done
**Implementation**: `demo/test/Spec.hs`
**Production modules**: none (test driver only)
**Sprint budget**: no production Haskell or new type contract; one driver entry and one runtime assertion.
**Substrates**: linux-cpu
**Contracts checked**: `DEVELOPMENT_PLAN/development_plan_standards.md`,
`documents/engineering/testing.md`,
`documents/languages/haskell.md`

#### Objective

The demo test driver establishes UTF-8 before locale-dependent source reads or the first demand of
its standard handles, so the same complete host-static gate passes on Windows and Linux.

#### Deliverables

- The demo initializes the test driver's locale to UTF-8 before its first source read, runner
  dispatch, or standard-handle use.
- The runtime case checks that the locale is UTF-8. The existing Unicode case name exercises the
  real reporter.

#### Validation

Run the native demo suite, including the Unicode case and the actual locale assertion. The
complete-checkout static gate retains both Cabal projects and the Python checks.



On 2026-10-28, the driver repair passed the same complete, unfiltered host-static routes with
GHC 9.12.4/Cabal 3.16.1.0:

- Native Windows 11 x86_64: cabal test all from core/ passed 3,315 cases in 488.14 seconds in the
  final serial run; the provider-live suite reported its declared not-requested Unsupported result.
- Native Windows demo workspace: plain cabal test all passed all 165 demo cases in 6.21 seconds
  and its dependency core suite's 3,315 cases in 589.18 seconds. The original ConfigSpec case
  "an orchestrator cannot be given a service role at all (§ 15.9)" printed and passed, and the new
  actual locale-state case passed. The threaded-RTS component contract is unchanged.
- Native-filesystem Ubuntu 24.04.4 x86_64 CPU container: core/ passed 3,317 cases in 606.75 seconds;
  the demo workspace passed 165 demo cases in 4.39 seconds and 3,317 dependency core cases in
  607.49 seconds. Provider-live suites reported their declared not-requested result.
- Native repository root: poetry run python -m hostbootstrap.check_code passed Ruff, Black and
  Mypy; poetry run python -m hostbootstrap.test_all passed all 376 tests with 100% coverage.

The test-driver change is 11 added/2 removed lines, with zero production modules. setLocaleEncoding
utf8 is the first main IO action; exactly one runtime locale assertion is added. Independent review
confirms the original test tree, Unicode title and complete RTS check remain. No skip, name change,
quiet test option, handle/console mutation or extra process entrypoint was introduced in the suite.
The moved locale task is removed from 24.57; its seven unrelated planned deliverables remain.
JJ, testing and Haskell encoding claims match both actual drivers.

A concurrent standalone Windows core run reported one failure out of 3,315, with the case detail
lost in tool and harness output truncation. The unchanged tree passed the same dependency core
suite in demo/ and then the exact standalone cabal test all command serially. The serial observer
retained failure context in memory and reported none; it supplied no selector or test option.
No cause or code correction is claimed for that isolated earlier core result. The final successful
unfiltered gates above establish this completion evidence; the earlier failed runs remain failed.

#### Remaining Work

None.

### Sprint 24.1b: The demo constructs activation manifests through the checked producer [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/test/CommandsSpec.hs`
**Production budget**: at most 400 changed nonempty production lines across at most three modules; one named contract/type or one caller adoption
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/unrepresentable_state.md`

#### Objective

Adopt the real producer at the sole external production manifest construction site. This is one
caller adoption and no library representation or verifier change.

#### Deliverables

- Use ActivationManifestInput and activationManifest at the actual demo construction boundary.
  Propagate refusal through the existing command result before signing/launch; no error,fromRight,
  default candidate or raw compatibility producer.
- Remove its now-unused constructor-bearing manifest import; import only ActivationManifestInput(..)
  and activationManifest alongside the six existing used functions. No manifest type/getter is used
  after adoption,so do not add an unused abstract type or getter import.
- Preserve all field values/order,secret measurement,revision,broker route and canonical bytes.
  Adopt only actual demo controls; keep core/compiler/privacy controls unchanged.

#### Validation

Dated2026-11-02 CommandsSpec adds two checked activation DATA cases. The actual private For source
slice holds the complete contiguous12-expression record/order,single factory,forced Either/die before
render/sign/install,and no raw fallback. Genuine finalized registry/config web and daemon DATA
exercises public factory success/roundtrip and exact empty-rollout refusal. This is DATA plus source-
join proof,not private command runtime execution: no StepExecution forgery,sidecar seam or copied lexer.
Earlier caller daemon-stop/binary-install/measurement and preexisting execution order remain unchanged.

The baseline at17:35:57.504812 UTC captures41 texts,934 Haskell files and640 fixtures; unchanged
demo Cabal is added at17:36:36.659066 UTC,42 texts total,af23af0f48f91cc1f474f5e861266d91f9ef25c675d117f7723013c7a45a1ebd.
Production Commands6e6dbd3a155fd8285575e3682b7b9d56099e6e63bf5327f31e3b2997a120be7a is37/37
changed lines in one module,no new type. Full reversal and all twelve expressions/order pass.
SIX old Activation functions remain exact(import totals7 to8); correcting the external seven-functions
assertion changes no source. All role/key/measurement/sign/install/caller bodies remain raw-exact.
CommandsSpec90003380ec4017f332f9411c6d6d59d15d171d0a816d124bc34b72a0d406dedc is118/119 lines;
eleven spans restore its whole baseline. All80 old literal labels/165 cases/helpers stay exact.
Doc8183639b6877c102a04064c0ebc04ea5e62c1ba2ecba836a903bea01cd2ab27b adds only6/7 lines.

| Native Windows build/selection | UTC start to end,2026-11-02 | Wall seconds | Actual result |
|---|---|---:|---|
| demo/:cabal build all |17:38:24.101056 to17:39:53.677279|89.576785|parent0,frozen production/metadata;only Cabal index-age advisory,no GHC diagnostic|
| demo/:cabal build hostbootstrap-demo:test:hostbootstrap-demo-test |17:42:19.390238 to17:42:39.938929|20.548818|parent0,empty stderr,rts_thr,frozen source/metadata|
| two new DATA/source cases |17:44:21.489482 to17:44:21.624070|0.134573|All2 passed,0.11 reported seconds,parent0/empty stderr|
| complete native demo suite |17:44:21.764680 to17:44:26.942732|5.178067|All167 passed,5.15 reported seconds,parent0,frozen source/binary/plan|

The initial runner stopped before catalogue/execution because the optional plan-reported demo
build-info path is absent. The corrected runner explicitly freezes existing demo/cache/plan.json plus
actual binary and claims no missing artifact. Captured old host-teardown refusal diagnostics are from
existing negative tests catching ExitFailure1. No relevant processes survive the completed suite.

| Host-static command on retained Linux | UTC start to end,2026-11-02 | Command seconds | Actual result |
|---|---|---:|---|
| core/:cabal test all --test-show-details=direct --test-options=--hide-successes |17:48:03.779356 to17:53:16.847605|313.070204|All3935 passed,307.58 reported seconds,Cabal PASS,parent0|
| demo/:cabal test all --test-show-details=direct --test-options=--hide-successes |17:48:03.779219 to17:53:17.087335|313.310074|All167 demo passed,1.59 seconds;All3935 core passed,308.75 seconds;both Cabal PASS,parent0|
| root/:poetry run python -m hostbootstrap.check_code |17:48:03.778989 to17:48:04.651720|0.872714|Ruff/Black/mypy pass,parent0|
| root/:poetry run python -m hostbootstrap.test_all |17:48:03.793627 to17:48:10.970116|7.176516|376 passed,6.01 reported seconds;100% coverage,1585 statements/460 branches,zero misses/partials;parent0|

Every frozen-after check passes. Expected negative-fixture stderr is retained; actual suites/parents
pass. Provider-live explicitly reports Unsupported/not requested,no live claim. Both core captures
account for28 families,64 supported/26 refusals,root(1,0),POSIX(2,0),Windows jobs(0,5).
Final5-file sync passes17:47:25.221280 to17:47:25.317556 UTC in0.096255 seconds.
Root equality passes1060 files/exact934 Haskell paths17:47:25.712197 to17:47:25.989065 UTC in
0.276851 seconds,parent0; extra metadata is the positively captured unchanged demo Cabal file.
Independent initial audit17:51:29.809914 to17:51:49.136132 UTC passes in19.326346 wrapper/
19.254226 body seconds. Final postgate source audit17:59:11.386031 to17:59:36.504421 UTC passes
in25.118553 wrapper/25.036081 body seconds,parent0,first run. Held snapshot digests match:
all934940c0223e0fcb102c1f2cbe956691ac6edaf406a427b5784ae71736198932b0c,
unchanged core909bf8b9df0aced12e1734b582b44fc772ec10325df362cf04d1487599053fb997f,
docs951721872c19fef21e4e0fb8ff53618a8084b15e40aaaf4a96a758df0f286e811d.
Both demo modules/one doc completely reverse; all932 other Haskell files,entire core,ActivationSpec43,
compiler spec/eight positives/640 fixtures/97 pins,Rooted/Handoff/Recovery a6/Relay4292/capability/
path/response/readers,18 hashes/helper suffix,57 homes/109 paths,Main104/selected-five,core metadata,
demo Cabal/actual native plan+binary and HEAD pass.

Compiled Phase1 digest remains0d111e033fc7e7ed6ed0161f4021889092eb9fecb68c1ff73ee8d08badd905b7;
query17:59:11.347649 to17:59:11.865188 UTC passes in0.222822 GHC/0.478187 wrapper seconds,0/
empty stderr. Linux process/metadata17:59:27.082350 to17:59:27.491403 UTC passes in0.409057
seconds,0:original StartedAt/init/two RW mounts,idle/four metadata exact. Native process audit
17:59:27.013472 to17:59:27.077496 UTC passes in0.060578 seconds,0:no test/GHC/Cabal survivors.
Source and prose remain frozen through gates/final audits. The phase's own gate remains due.

Closed-status native DocValidatorSpec passed all 17 cases at 2026-11-02T18:05:36.671564+00:00 to 2026-11-02T18:05:42.949637+00:00,
6.278091 wall seconds, exit 0/empty stderr, with closed status and frozen test/Cabal bytes unchanged.
The scoped plan/README diff check passes.

#### Remaining Work

None.

### Sprint 24.1c: Refine demo Harness run keys [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Config.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`

#### Objective

Make demo Harness run keys validated values while preserving their Dhall representation.

#### Deliverables

- Refine decoded and programmatically constructed run keys through `mkTestCaseProfile`.
- Project the retained valid cluster profile without a partial conversion.
- Reject invalid keys at config decoding and exercise the public smart constructor.

#### Validation

On 2026-11-08, all 168 demo cases pass on the x86_64 `hostbootstrap-linux-d` WSL2 host.
Demo Harness run keys are refined through the core's constructor during Dhall decoding and
programmatic assembly; invalid names are refused and a valid Harness configuration round-trips
through its unchanged text representation. The value retains its validated profile for total
projection. Demo command constructor matches remain for the following sprint.

Both workspaces build warning-clean on Linux and native Windows; Windows establishes compilation
only. The host uses Ubuntu 24.04.5, Linux 6.18.54.1-microsoft-standard-WSL2, GHC 9.12.4 and Cabal
3.16.1.0. Each command verifies the same frozen 1194-file manifest before and after execution in both
source trees; suite temporaries use `/hbt`.

| Command | Start UTC | End UTC | Seconds | Result |
|---|---|---|---:|---|
| `cabal test all` from `core/` | 2026-11-08T08:22:01.720985+00:00 | 2026-11-08T08:33:43.691624+00:00 | 701.975200 | 5245 core cases; exit 0 |
| `cabal test all` from `demo/` | 2026-11-08T08:22:01.720999+00:00 | 2026-11-08T08:32:41.076465+00:00 | 639.359621 | 5245 core and 168 demo cases; exit 0 |
| `poetry run python -m hostbootstrap.check_code` | 2026-11-08T08:22:01.721133+00:00 | 2026-11-08T08:22:02.516976+00:00 | 0.795850 | ruff, Black and mypy pass; exit 0 |
| `poetry run python -m hostbootstrap.test_all` | 2026-11-08T08:22:01.720939+00:00 | 2026-11-08T08:22:07.498046+00:00 | 5.777140 | 376 Python cases; 100% coverage; exit 0 |

Artifacts: `hostbootstrap-16-55ba-demo-focused-o5erhvc9` and the
`hostbootstrap-16-55ba-{linuxcore,linuxdemo-build,windowscore,windowsdemo}-*`, and `hostbootstrap-16-55ba-gate-*`
result directories under `D:/CodexScratch/hostbootstrap-test-temp/`. The complete composed phase gate
remains owed.

#### Remaining Work

None.

### Sprint 24.1d: Adopt profile accessors in demo commands [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`

#### Objective

Use the refined profile accessors in the demo command routes.

#### Deliverables

- Replace profile constructor matches with the pattern-free accessor.

#### Validation

On 2026-11-08, all 168 demo cases pass on the x86_64 `hostbootstrap-linux-d` WSL2 host.
Demo commands now use `clusterProfileRunKey` for scope labels and Harness-only branches; existing
routing, teardown, and profile cases remain green. The unchecked constructor is sealed in the
following sprint.

Both workspaces build warning-clean on Linux and native Windows; Windows establishes compilation
only. The host uses Ubuntu 24.04.5, Linux 6.18.54.1-microsoft-standard-WSL2, GHC 9.12.4 and Cabal
3.16.1.0. Each command verifies the same frozen 1194-file manifest before and after execution in both
source trees; suite temporaries use `/hbt`.

| Command | Start UTC | End UTC | Seconds | Result |
|---|---|---|---:|---|
| `cabal test all` from `core/` | 2026-11-08T08:36:50.238880+00:00 | 2026-11-08T08:48:23.761940+00:00 | 693.527569 | 5245 core cases; exit 0 |
| `cabal test all` from `demo/` | 2026-11-08T08:36:50.238876+00:00 | 2026-11-08T08:47:32.104407+00:00 | 641.869700 | 5245 core and 168 demo cases; exit 0 |
| `poetry run python -m hostbootstrap.check_code` | 2026-11-08T08:36:50.239090+00:00 | 2026-11-08T08:36:51.023540+00:00 | 0.784458 | ruff, Black and mypy pass; exit 0 |
| `poetry run python -m hostbootstrap.test_all` | 2026-11-08T08:36:50.245761+00:00 | 2026-11-08T08:36:57.153814+00:00 | 6.908101 | 376 Python cases; 100% coverage; exit 0 |

Artifacts: `hostbootstrap-16-55bb-demo-focused-863usi7g` and the
`hostbootstrap-16-55bb-{linuxcore,linuxdemo-build,windowscore,windowsdemo}-*`, and `hostbootstrap-16-55bb-gate-*`
result directories under `D:/CodexScratch/hostbootstrap-test-temp/`. The complete composed phase gate
remains owed.

#### Remaining Work

None.

### Sprint 24.1e: Bind the demo VM provider plan to its backend description [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Have the demo VM provider node declare the same target inputs from which its backend is built.

#### Deliverables

- Bind Incus, Lima, and WSL2 provider descriptions to their corresponding backend construction without
  independently drifting copies of the inputs.

#### Validation

Exercise exact target binding and changed target refusal in `CommandsSpec`, then run the host static gate.

On 2026-11-16 the call-site audit found that `demoChainFor` receives the canonical root, while the
VM-stack helpers and independently reconstructed child plans do not retain the original host root.
The implementation must preserve child-local plan reconstruction as well as bind the root plan's
provider description to the exact backend inputs; a runtime current-directory lookup alone is not
evidence of the admitted root. Implementation and validation remain open.
The immediate-target projection validates frame labels, ancestry and lift routes; it admits the
child-local plan independently. The root-only provider declaration can therefore stay on the root
plan, while nested reconstructions retain their local plans. Tests must cover that projection as well
as the three root provider descriptions.
The root plan now constructs a description and the VM action compares it with its runtime inputs
before provisioning; backend construction consumes the retained description. The demo executable built
successfully. The first demo test run passed 169 of 170 cases; its source guard expected the prior
VM action signature. After updating the guard, all 170 demo tests passed, including the three provider
descriptions, changed-root and missing-description refusals, and the existing child projection cases.
The Python checks and all 384 tests passed. Both full Cabal gate legs passed: 5,536 core
cases in 1,277.14 seconds from `core/`, and 170 demo cases plus 5,536 core cases in 1,270.71
seconds from `demo/` on dedicated SSD-backed WSL2.

#### Remaining Work

None.

### Sprint 24.1f: Bind the demo Direct provider plan to its backend description [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Have the demo Direct provider node declare the same target inputs from which its backend is built.

#### Deliverables

- Bind the Direct provider description to the backend construction without independently drifting inputs.

#### Validation

Exercise exact target binding and changed target refusal in `CommandsSpec`, then run the host static gate.

On 2026-11-16 the root Direct plan was changed to declare its canonical root and configured base
image, and the reservation passes that description to backend construction after checking the host
image. Child-local plans omit the host-only description. All 171 demo tests passed, including exact
root and image binding and refusal of a changed or missing image declaration. Python checks and all
384 Python tests passed. The complete host static gate passed on 2026-11-16: the core leg ran
5,536 tests in 1,255.50 seconds; the demo leg ran 171 demo tests and 5,536 core tests in
1,255.88 seconds on dedicated SSD-backed WSL2.

#### Remaining Work

None.

### Sprint 24.1g: Bind the demo share declaration [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Bind the demo's share plan declaration to the exact share used by its backend.

#### Deliverables

- One shared declaration supplies the canonical host and guest paths to the root plan and share consumer:
  `demoPlannedShare` derives the share, `demoShareProbeDescription` declares it on the copy-source node, and
  `admitDemoShareDescription` recomputes it in `runCopySource` from the canonical root and refuses any other
  declaration.

#### Validation

- `demo/test/CommandsSpec.hs` "the copy-source share declaration binds the backend's exact share": for each VM
  substrate the copy-source node declares exactly the planned host durable root and guest target, which the
  executor admits; another project root, a changed guest target, and a missing declaration are refused.
- Incus and Lima keep the host path as the guest path, so a Linux CPU or Apple Silicon plan built over a Windows
  temporary root names a non-POSIX guest path and plan admission refuses its share probe. `admitPlanOnHost`
  accepts exactly that refusal on a Windows gate host, and the cases that build those plans assert their
  contents on POSIX gate hosts.

2026-11-19, native Windows 11 Pro 10.0.26300 x86_64, GHC 9.12.4: the complete host static gate passed —
`cabal test all` from `core/` passed 5,586 core tests in 838.78 seconds; `cabal test all` from `demo/` passed 172
demo and 5,586 core tests; `check_code` passed and `test_all` passed 384 tests. On the dedicated Linux VM
(Ubuntu 24.04.5 x86_64, GHC 9.12.4) the demo suite passed all 172 cases, including the Incus and Lima plan
assertions.

#### Remaining Work

None.

### Sprint 24.1h: Bind WSL2 provider and share preparation [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/durable_state.md`, `documents/architecture/ownership_invariant.md`

#### Objective

Keep the global WSL2 wall on its own host authority and run registration, readiness, share and
alias through the checked provider effects.

#### Deliverables

- The provider provision gate is declared from the admitted WSL2 backend before wall application.
- The strong backend owns registration and requests the exact readiness successor. The share and
  alias bind their concrete calls from the retained provider and share.

#### Validation

2026-11-25, native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0:
the core WSL2, WSL disk, WSL global wall, provider backend, provider reconcile, and documentation
fixtures passed 512 cases in 128.70 seconds. The demo suite passed 178 cases in 1.61 seconds,
including the single-route share and alias regression. Native WSL2 evidence belongs to Phase 28.

#### Remaining Work

None.

### Sprint 24.2: The application, registry, and accelerator daemon [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Web/`, `demo/src/HostBootstrapDemo/Container.hs`,
`demo/src/HostBootstrapDemo/Accelerator/`, `demo/chart/`, `demo/web/`
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/engineering/accelerator_daemon.md`

#### Objective

A real application with real dependencies.

#### Deliverables

- A web service and single-page application, served through the cluster, with an idiomatic Dockerfile.
- A single-binary in-cluster registry backed by object storage, with a finalized registry plan that renders
  redirect configuration as output and requires a settled route before an image push.
- An accelerator daemon reached over a private listener with a CBOR round trip, placed per substrate: in-cluster
  behind a service address on Linux, host-native through its exact runtime-resolved loopback exposure on Apple
  and Windows.
- The daemon's readiness is observed rather than slept for, and its launch uses the sealed invocation-shape
  boundary so a pre-readiness failure writes its cause somewhere readable.
- The application, registry, and accelerator variants expose only their finalized service interfaces; demo
  orchestration does not acquire lifecycle authority from an application callback.
- `Accelerator.Protocol` is a strict, deterministic CBOR decoder for bytes from the WebSocket peer: trailing
  bytes, an unknown message type, a missing or wrong-typed field, a duplicate map key, invalid UTF-8, an
  indefinite length, and truncated input each refuse with their own reason. A map value is dispatched on its
  CBOR major type, so a malformed text value reports the text fault, never `expected CBOR double`.
- `Accelerator.Daemon` refuses a malformed endpoint at startup, holding its port as the core
  `HostBootstrap.Network` `Port`; bounds connect and handshake by a deadline raced against the shutdown file;
  reports an undecodable or non-request frame as a protocol error distinct from a clean disconnect; and lets
  asynchronous exceptions, including the per-request `timeout`, propagate through worker-session teardown.

#### Validation

`CommandsSpec` proves the provider-/host-local adopters (`deployObjectStoreAction`, `deployRegistryAction`,
`pushImageAction`, `exposeAction`, and the host accelerator's `withHostAcceleratorExposure`) open only the
resolved exposure for their semantic service and construct no fixed local endpoint. The test-case clients in
`demoAssert` address the fixed cluster-internal NodePorts (`30080`, `30500`) from inside the cluster frame and
are not resolved-exposure clients. The live `10/10` matrix exercises those clients after the later exposure
adopter closes. Dated evidence, 2026-08-23: the focused `CommandsSpec` source and value checks passed 58/58 and
the complete demo gate passed 142/142 under `--ghc-options=-Werror`.

Closure requires these `AcceleratorRuntimeSpec` cases to exist and pass in `cabal test hostbootstrap-demo-test`
from `demo/`: the protocol negative table, the endpoint refusal table, the readiness-marker table, the
daemon-loop branch cases, the supervisor exhaustion and start-failure cases, the teardown-timeout case, and the
worker-seam cases named under Remaining Work; then the demo host-static gate.

Dated evidence, 2026-12-07: from `demo/`, `cabal build hostbootstrap-demo-test` under the committed `-Werror`
policy succeeded and the whole `hostbootstrap-demo-test` binary passed 264/264, of which the focused
`AcceleratorRuntimeSpec` and `AcceleratorSpec` groups are 89 cases. The cases that closed this sprint are: the
protocol negative table and the 24-, 255-, 256- and 65536-byte text round trips; the endpoint refusal table
(empty host, `abc`, `1:2`, `0`, `-1`, `70000`, `0x7531`, an empty port, and an over-long digit string); the
readiness-marker cases (removed after a failed connect, after stopping, and after a protocol error, and a no-op
without a marker path); the loop branches (a failed connect then reconnect, a connection that ends before
shutdown, a request past its deadline, a worker that reports failure, and a malformed frame reported as a
protocol error rather than a disconnect); frame classification of garbage bytes and of a result or failure
message; the stop that blocks past the request deadline, which yields the timed-out event with one session
start and one stop and no retry (it was seen to fail with the `SomeException` catch restored); the connect
deadline and the connect abandoned at shutdown against a peer that never answers the handshake; the supervision
cases for an add that always fails, a start that returns a refusal, and a start that throws `IOException`; the
`startWorkerSession` missing-executable refusal and non-numeric-output cases; and the `AcceleratorSpec` case
that a worker spec's hash equals the hash of its own source and names its artifact directory. `fourmolu
--mode check` and `hlint` are clean on the changed demo modules.

#### Remaining Work

None.

### Sprint 24.3: The five-case test matrix from decoded config [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Config.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/ConfigSpec.hs`, `demo/test/CommandsSpec.hs`,
`demo/playwright/playwright.config.ts`, `demo/playwright/package.json`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/operations/demo_runbook.md`

#### Objective

Generate the matrix from configuration, not from Haskell source.

#### Deliverables

- Five compiled cases: `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and
  `durable-readback`; two config variants; ten report-card rows.
- `durable-readback` writes through the web service and reads the same bytes back from the plan-owned durable
  root without receiving or invoking a lifecycle callback.
- `TestConfig` carries a declared `testVariants` set, and `demoTestMatrix` projects the run matrix out of it, so
  adding, renaming, or removing a variant is an edit to the generated `<project>.test.dhall` rather than to a
  Haskell module. `test init` writes the two the demo ships with.
- Each declared name is validated into a `VariantId` while the matrix is being built — before the run acquires
  anything. An empty set is the core's own `EmptyVariantRegistry`, duplicates are its `DuplicateVariantIds`,
  and a malformed name is `InvalidVariantDeclaration`.
- The demo's `TestSuite` supplies the safety probe, assertion environment, typed case matrix, per-case
  assertions, and post-reverse absence assertion. It receives no lifecycle callback; the harness engine owns
  and retains the exact Harness plan.
- `registry-persistence` fails when the registry restart itself fails, and passes only after a registry pod
  with a new UID serves `tags/list` again. Every case's reachability probe reports a deterministic lift or
  container failure as a failure carrying its cause, not as an unreachable service after the full poll budget.
- `pristine-bootstrap` stages the source tarball inside a fresh per-run temporary directory and treats any
  nonzero `tar` exit as fatal, since host `tar` is bsdtar on Windows and macOS.
- The Playwright config names its actual target: the chart's web Service at the Kind node's NodePort 30080,
  with `BASE_URL`, `EXPECTED_MESSAGE` (required), and `EXPECTED_ACCELERATOR_BACKEND` set by the harness.

#### Validation

`ConfigSpec` covers the projection directly: the matrix's variants are the declared ones, a third variant
appears from a config edit alone, each variant carries its own served message, every case runs under every
declared variant, and each of the empty, malformed, and duplicate declarations is refused before the run.
`CommandsSpec` covers the immediate stack assertions and the lifecycle-free declarative write/read shape.
Dated evidence, 2026-08-22: the decoded two-variant registry expanded the five compiled cases into ten report
rows and the complete demo suite passed 138/138 with `--ghc-options=-Werror`.

Dated evidence, 2026-12-07: the rewritten assertions are covered by new `CommandsSpec` cases
`the registry pod UID is read as one jsonpath argument with no shell`,
`registry persistence fails on a failed restart, an unchanged pod, or lost tags and passes only on a replaced served pod`,
`a cluster service probe fails at once on a lift or docker run failure and retries a refused connection`, and
`every nonzero tar exit is fatal even when a tarball was written`, and by the `ConfigSpec` case
`the compiled case set is the operator-facing five`, which compares the production `demoCases` ids to the literal
list. From `demo/`, `cabal build all` was clean under `-Werror` and the complete `hostbootstrap-demo-test` binary
passed 264/264; fourmolu check passes on `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
and `demo/test/ConfigSpec.hs`. The live `10/10` matrix exercises the rewritten assertions on the next acceptance
run.

#### Remaining Work

None.

### Sprint 24.4: Plan-owned profile/root and service-target projection [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `demo/src/HostBootstrapDemo/Container.hs`, `demo/test/CommandsSpec.hs`,
`demo/test/ConfigSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config`,
`HostBootstrapDemo.Container` (3; cap 3)
**Sprint budget**: no new named contract and no lifecycle call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Project both demo scopes' profile/root terms alongside their exact project plan and close the published-artifact
provenance boundary without adopting lifecycle consumers in this projection-only sprint.

#### Deliverables

- Production and Harness command assembly retain one exact `ProjectPlan`; `RunProfile` remains descriptive
  configuration and never becomes independent lifecycle authority. The Production codec admits only
  `ProductionRun` and the Harness codec admits only `HarnessRun` named by its `harnessRunName` authority; the run
  name is a validated single-path-segment newtype, so `runDurableHostPath` is total.
- One digest-checked demo projection (`canonicalDemoConfigProjection`) re-renders the config, compares its digest
  with the retained one, and returns resources, replica count, the public and accelerator ports, the semantic
  service targets, and canonical durable host root. Production projects preserved `.data`; Harness projects
  `.test_data/<run>` under its run bracket. The semantic cluster-internal service targets it returns
  (`registry` 30500, `web` 30080, `object-store` 30900, `accelerator` 30081) are fixed demo constants, not
  config fields; the digest check gates the config-derived members only, and the chart values and the
  in-cluster test-case clients restate the same NodePorts.
- The guest mount source and `PreserveOnReverse` resource derive from the same canonical durable-root projection;
  this sprint exposes the joined terms but does not adopt later lifecycle call sites.
- Every derived build passes `--pull`; the host-native lane resolves the published base tag to a repository
  digest and builds `FROM` that within-run reference without writing it to config or the repository. Only a
  RepoDigest whose repository equals the tag's own repository can pin the reference: an image with no such
  RepoDigest is the stale-local case and refuses, and two distinct matching digests refuse as ambiguous.
- This sprint exposes assembly/provenance inputs for later packages only. Provider, cluster, chart, and teardown
  consumers remain owned by their numbered adoption sprints and receive no premature plan-owned claim here.

#### Validation

`CommandsSpec` and `ConfigSpec` cover both scope projections, durable-root identity, Harness isolation,
`--pull`, the `pinnedBaseReference` join and its malformed-digest refusal, and the `baseDigestArgs` inspection
argv. The demo host-static gate must pass. The named-module and 400-line budgets are checked before
implementation; overflow is split into a new sprint rather than expanding this one. Sprint 24.30 owns live
confirmation. Dated evidence, 2026-08-23: the digest-checked projection, both scope projections, base-digest
pinning, and absence guards passed in the complete 142-case demo gate under `--ghc-options=-Werror`.

Dated evidence, 2026-12-07: `publishedReferenceFromInspect` now selects the published reference for both
`resolvePublishedBase` and `resolvePublishedBaseInVM`, and buildProjectContainer is deleted. The `CommandsSpec`
case `published reference selection keeps only the tag's own repository digest` covers empty and whitespace-only
output, one matching line, a foreign repository sorted before the match, a foreign-only listing, two distinct
matching digests, and a non-`sha256` digest. The Production and Harness codecs are refined by
`productionProjectCodec` and `harnessProjectCodec`; the existing `HarnessRunKey` newtype from the run-key sprint
is the validated single-segment run name, and `runDurableHostPath` now returns `Either String` instead of calling
`error`. New `ConfigSpec` cases: `each profile codec refuses the other scope's profile`,
`a run name is one safe path segment`,
`assembly keeps Production on ProductionRun and gives a Harness run its own profile` (through the new
`demoHarnessConfig`, which `demoAssemble` calls), and
`plan config projection digest is the core-admitted canonical digest` (derived from
`renderScopedProjectConfigBytes`). From `demo/`, `cabal build all` was clean under `-Werror`, the complete
`hostbootstrap-demo-test` binary passed 274/274, and fourmolu check passes on the changed files.

Closure requires the `CommandsSpec` RepoDigest-selection table and the `ConfigSpec` codec, assembly, and
digest cases named under Remaining Work to exist and pass in `cabal test hostbootstrap-demo-test` from `demo/`,
followed by the demo host-static gate.

On 2026-12-09 the last item, the codec's run-name equality, closed through
[Sprint 24.92](#sprint-2492-the-harness-codec-refuses-another-runs-config-done): `cabal test hostbootstrap-demo-test` from
`demo/` passed 344 of 344, including `ConfigSpec`'s "each profile codec refuses the other scope's profile" with its other-run
refusal.

#### Remaining Work

None.

### Sprint 24.5: Authored provider resources and exact direct-parent join [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`,
`HostBootstrapDemo.Commands` (3; cap 3)
**Sprint budget**: one new named type, `ProviderResourceDeclaration`, and no call-site adoption; at most 400
production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/engineering/resource_budgeting.md`, `documents/operations/demo_runbook.md`

#### Objective

Let plans author provider resources at their actual target frames, then prove each cluster has exactly one
immediate provider parent.

#### Deliverables

- `HostBootstrap.Step` adds the sole named type `ProviderResourceDeclaration` and a closed declaration
  extension whose target is only the current frame or its unique immediate child; callers supply neither raw
  frame text nor a resource key.
- `Lifecycle.Plan` validates, retains, and hashes the declaration and resolves the `ProviderResource` frame
  from it: the current frame, or the unique immediate child. The closed provider family keys its resource as
  `core:deploy-vm` (`plannedKindKey ProviderResourceKind`). A `core:deploy-vm` step with no declaration
  resolves its provider at its own executing frame; this is the compatibility rule the undeclared core
  fixtures rely on, and both demo topologies declare explicitly.
- Validation refuses duplicates, a child target without exactly one declared descent, an absent topology
  target, and any declaration inconsistent with the node's exact resource prefix.
- The demo's pure projection enumerates only plan-admitted declarations, resolves each cluster frame's unique
  immediate parent, and joins it to exactly one provider at that frame; zero, duplicate, ancestor, sibling, or
  wrong-frame candidates fail before backend work.
- VM topology declares the provider at the VM target frame (`providerResourceAtImmediateChild`), while Direct
  topology declares its host reservation at the current metal frame (`providerResourceAtCurrentFrame`) on the
  same `core:deploy-vm` operation. The Direct and VM provider resources share that operation key; the backend
  origin, package route, and carried adapter identity distinguish them, and the Direct graph creates no VM
  resource.
- On WSL2 the provider storage preflight reserves the swap file beside the distribution disk:
  `withWsl2SwapStorage` returns the budget with storage increased by the memory size in whole GiB, rounded up.
- One rule places a provider resource on every route. `resourceFrame` decides its frame and admission (one
  `ProviderResourceDeclaration`, or the undeclared `core:deploy-vm` compatibility rule).
  `validateGraphResource` checks a provider-kind resource against that frame, not the authoring step's frame.
  `forwardKernel`'s dependency view, which feeds `withNodeResourceOfKind` and `withPlannedStepResourceOfKind`,
  carries the same frame and admission. One provider key under one `planId` therefore has one frame whichever
  route mints it.

#### Validation

`ProjectPlanSpec` covers current-frame and child-frame projection, `StepSpec` covers the
`DuplicateProviderResourceDeclaration` and `ProviderResourceChildWithoutUniqueDescent` refusals, the
compile-fail fixtures cover hidden construction, and `CommandsSpec` covers stable identity, VM and Direct
success, and every ambiguous or mismatched join. The core and demo host-static gates must pass.
The named-type/module/line budgets are checked before implementation; any second type, adoption, fourth module,
or over-400 estimate is split into another sprint.

Dated evidence, 2026-08-22: the core gate passed 2,387/2,387 and the demo gate passed 126/126 plus its nested
core 2,387/2,387, all with `--ghc-options=-Werror`.

Dated evidence, 2026-12-07: `withWsl2SwapStorage` is exported and covered by the `CommandsSpec` case
`the WSL2 swap reservation adds the memory size in whole GiB to storage` (the default 10GiB memory and 80GiB
storage give 90GiB with CPU and memory unchanged; `1500MiB` rounds the swap up to 2GiB; `10240MiB` is exactly
10GiB and `10241MiB` rounds to 11GiB). `validateGraphResource` now takes the resource kind and checks a provider
resource against the frame `resourceFrame` places it at, so `withPlannedEdge` and `withProviderGuestAliasProjection`
accept a provider declared at its immediate child. `forwardKernel` nodes carry resource members (key, resource
frame, provider admission) built by the same `resourceFrame` rule, and `withNodeResourceOfKind` admits a provider
by that admission instead of the literal `core:deploy-vm` comparison. New `ProjectPlanSpec` cases:
`a provider declared at its immediate child places one resource on the graph, edge, and alias routes` and
`the node route and the plan route place a declared provider at the same key and frame` (including a
`projectStep "direct-provider"` carrying `declaresProviderResource`). From `core/`, the `ProjectPlanSpec`,
`ReconcileSpec`, `ChainSpec`, `StepSpec`, `LifecycleSpec`, `ProviderBackendSpec`, `ProviderReconcileSpec`, and
`ClusterReconcileSpec` groups passed 964/964 and `DocValidatorSpec` passed 39/39. From `demo/`, `cabal build all`
was clean under `-Werror` and the complete `hostbootstrap-demo-test` binary passed 275/275.

Closure requires the `CommandsSpec` swap-storage cases and
the `ProjectPlanSpec` provider-frame cases named under Remaining Work to exist and pass in
`cabal test hostbootstrap-demo-test` from `demo/` and `cabal test all` from `core/`, then both host-static
gates.

#### Remaining Work

None.

### Sprint 24.6: Neutral exact-plan execution package [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Lifecycle.Execution.Internal`, `HostBootstrap.Lifecycle.Plan`,
`HostBootstrap.Reconcile` (3; cap 3)
**Sprint budget**: one new named type, `PlanExecutionPackage`, and no call-site adoption; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/generic_project_model.md`

#### Objective

Seed step execution with neutral canonical plan metadata without introducing an Execution-to-Plan import cycle.

#### Deliverables

- Cabal-private `PlanExecutionPackage` is owned by `Lifecycle.Execution.Internal` and contains only nominal plan,
  scope, frame, operation, resource-prefix, retained config-digest, and already-canonical metadata needed by an
  executing step; it does not contain `ProjectPlan` or a backend witness.
- `Lifecycle.Plan` owns the fixed projection that inspects the exact admitted `ProjectPlan` and emits only
  canonical neutral terms. `Reconcile.stepExecutionFor` is the sole package constructor joining those terms
  through the hidden constructor; `Lifecycle.Execution.Internal` never imports Plan or `ProjectPlan`.
- Demo action configuration is available only as canonical plan metadata emitted through its finalized codec;
  a typed consumer must re-render and match the retained digest before using projected fields.
- The package is carried by a dedicated hidden execution slot, not `CarriedResource`, and cannot be forged,
  replaced, decoded from public bytes, or reconstructed from independently supplied config.
- Forward step projections retain the same nominal package identity and exact resource prefix. A package for
  another plan, scope, or config cannot be constructed: `stepExecutionFor` has no runtime refusal path and builds
  every field, generation included, from the one `PlannedStep` whose nominal scope, `planId`, and `configId`
  indices match the `ProjectPlan`. Teardown receives no `StepExecution` package, so this sprint makes no
  reverse-consumption claim.

#### Validation

`ReconcileSpec` and compile-fail fixtures cover sole production, digest agreement, forward retention, hidden
construction, and an import-cycle guard; the nominal-role inventory and the compile-fail fixture prove that a
mismatched scope, plan, or config index does not type-check. The core host-static gate must pass. The sole-type,
module, and 400-line budgets are checked before implementation; overflow is split before work starts.

#### Remaining Work

None. Completed 2026-08-22. The nominal Cabal-private `PlanExecutionPackage`, dedicated `StepExecution` slot,
plan-owned neutral-term projection, sole reconciler producer, config-digest continuity, forward-prefix
retention, hidden-construction fixture, nominal-role inventory, and import-cycle/source-owner guards are
implemented. Together with Sprint 24.6a, the complete core host-static gate passed 2,389/2,389 under `-Werror`.

### Sprint 24.6a: Plan-indexed recursive frame carrier [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/FrameExecutor.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.FrameExecutor`, `HostBootstrap.Command.Child` (2; cap 3)
**Sprint budget**: no new named type; at most 200 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Retain the admitted plan index across the storeless recursive frame executor so its local step can consume the
sole plan-produced execution package without weakening either nominal boundary.

#### Deliverables

- The forward frame opener receives the interpretation's plan-indexed resource carrier and fixes the executor's
  root-plan index to that same admitted plan; the existing generative compatibility opener remains for reverse.
- Recursive child execution retains the exact `PlannedStep` and calls only `Reconcile.stepExecutionFor`; it no
  longer constructs an execution descriptor or package from received text.
- Signed plan/frame/node/gate checks still occur before the action, and the plan-indexed carrier remains hidden.

#### Validation

Focused recursive-frame/source-shape tests plus the complete core host-static gate. Check the two-module,
zero-type, and 200-line budgets before marking Done.

#### Remaining Work

None. Completed 2026-08-22. The plan-indexed opener, retained exact `PlannedStep`, and sole
`Reconcile.stepExecutionFor` child route are implemented. The focused executor boundary, constructor
compile-fail, and governed-document tests passed; the complete core host-static gate passed 2,389/2,389 under
`-Werror`.

### Sprint 24.7: Workload partition and exact plan slices [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `demo/test/CommandsSpec.hs`, `demo/test/ConfigSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config` (2; cap 3)
**Sprint budget**: no new named contract and no lifecycle call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/operations/demo_runbook.md`

#### Objective

Derive the demo's provider, cluster, and workload partitions and their exact frame-local slices from the
admitted plan package.

#### Deliverables

- The live cluster action (`deployKindAction`) takes its exact slice from its admitted `StepExecution`: the
  cluster slice is the execution's own config digest and frame, and the action refuses before backend work
  when `core:deploy-vm` (and, off the Direct lane, `core:copy-source`) is absent from the node's admitted
  dependency keys.
- The demo keeps no whole-plan role partition of its own: each action reads only its admitted
  `StepExecution`, and no uncalled slice projection stands beside the live path.
- Canonical demo config is re-rendered through the finalized codec and digest-matched against the execution's
  retained digest (`canonicalDemoConfigProjection`) before any config-derived resource, replica, port, or
  durable-root field is used. The cluster-internal service targets returned beside them are fixed demo
  constants that the digest does not cover.
- A digest mismatch refuses during pure projection, before budget admission or backend effects.

#### Validation

`ConfigSpec` covers the digest-matched projection and its mismatch refusal; `CommandsSpec` covers the cluster
action's provider, reconcile, cordon, readiness, and package order. Dated evidence, 2026-08-22: the full demo
gate passed 128/128 together with the nested core gate at 2,389/2,389. Closure required the deletion, the
`CommandsSpec` dependency-key refusal cases, and the demo host-static gate; the dated evidence below records them.

Dated evidence, 2026-12-07: demoExactPlanSlices, demoExactRenderedClusterConfig, demoClosedOperationPartition,
and demoProviderClusterJoin are deleted from `demo/src/HostBootstrapDemo/Commands.hs` with their exports and
the then-unused imports, and the source-text case `cluster config is derived only from the exact plan slices` is
removed. `deployKindAction` now admits the execution's dependency keys through the new pure exported
`clusterDependencyAdmission` (provider key always, share key unless the lane is Direct). The new `CommandsSpec`
case `the cluster action admits exact provider and share dependency keys` covers VM keys without
`core:copy-source` ("the exact provider share is absent"), keys without `core:deploy-vm` on both lanes ("the exact
provider is absent"), and the Direct lane admitting without the share key; the two source guards in
`the cluster action adopts exact provider, reconcile, cordon, readiness, and package order` now name
`providerKey = clusterProviderDependencyKey`. From `demo/`, `cabal build all` was clean under `-Werror`, fourmolu
check passes on the changed files, and the complete `hostbootstrap-demo-test` binary passed 275/275.

#### Remaining Work

None.

### Sprint 24.8: Domain-separated runtime dependency package [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Lifecycle.Dependency.Internal`,
`HostBootstrap.Lifecycle.Execution.Internal` (2; cap 3; Cabal metadata is not a production module)
**Sprint budget**: one new named type, `RuntimeDependencyPackage`, and no call-site adoption; at most 400
production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/binary_context_config.md`

#### Objective

Carry domain-separated canonical recovery commitments and a package-private fresh-probe route without creating
a Dependency/Reconcile/Execution import cycle or smuggling runtime authority through a generic carrier.

#### Deliverables

- Cabal-private `RuntimeDependencyPackage scope planId` is the sole named type. Its closed domain distinguishes
  provider and cluster recovery, and its canonical fields bind plan, scope, resource, frame, backend origin,
  generation, journal/receipt commitments, route, and expiry.
- The package may retain only a package-private bounded client route, never a backend or fresh-probe closure,
  and never retains or serializes
  `ManagedProviderHandle`, `ManagedProviderShareHandle`, `RunningProviderDependency`, `ClusterReadiness`, any
  generic managed handle, or receipt authority.
- A separate invocation-owned opaque live-service registry may hold a closure capturing the strong backend and
  managed handle/readiness source after its `StepAction`; the canonical package registry holds commitments and
  bounded client routes only. Both registries are private tuple fields, not additional named types.
- `Lifecycle.Execution.Internal` holds both interpretation-wide registries once per invocation and shares them
  across every `StepRuntime`, independent of per-step state and `CarriedResource`. Neither lower module imports
  Provider, Cluster, Reconcile, or ProjectPlan types, so the DAG stays acyclic.
- Package construction, domain opening, closure replacement, and public decoding remain hidden. Wrong domain,
  nominal identity, commitment, route, generation, or lifetime is rejected before a probe is attempted.
- The coordinate checks have one implementation: `openPackage` calls `openCoordinates` and adds only its
  journal and receipt checks. The live-service registry binds a route to exactly one registered package:
  installing a service under a route already held by another registered package refuses rather than evicting
  that package's closure.

#### Validation

`LifecycleDependencySpec`, compile-fail fixtures, and an import-cycle guard cover hidden construction, exact
commitments, domain separation, dedicated carriage, and the absence of every forbidden witness type. The core
host-static gate must pass. The sole-type/module/line budgets are checked before implementation; overflow is
split rather than weakening the boundary.

Closure required the behavioural registry and opener cases and the strengthened guards; the dated evidence below records them.

Dated evidence, 2026-08-22: focused package/domain/registry tests and the hidden-module compile-fail fixture passed;
the governed-document validator and `-Werror` build passed; and the full core host-static gate passed all
2,394 tests. The implementation adds one named type across two production modules and 241 significant
production lines, within the declared budgets.

Dated evidence, 2026-12-07: `replaceStepRuntimeDependencyService` now refuses with
`runtime dependency live route is bound to another package` when its route is held under a different
commitment and replaces only an entry with the same commitment (the one-route-one-package rule is stated in its
Haddock); `openPackage` applies `openCoordinates` and adds only the journal and receipt checks. New
`LifecycleDependencySpec` cases drive the registries through `StepRuntime`:
`a live service for an unregistered package is refused and the probe never reaches a closure`,
`a registered package without an installed service reports the absent service`, and
`one live route is bound to one registered package and the first closure survives a second install`, each
asserting the exact `Left` text and an `IORef` counter proving a refused closure never ran. The cluster-coordinates
case `cluster successor coordinates check domain, identity, generation, route, and expiry` now also asserts
`runtime dependency domain mismatch` for a provider package opened through
`withClusterRuntimeDependencyCoordinates` and a cluster package opened through
`withProviderRuntimeDependencyCoordinates`. The guards `each domain's coordinate check is an application of one
implementation` (names all three openers and asserts `openPackage`'s body references `openCoordinates`) and
`the leaf is acyclic and execution owns distinct canonical and live registry fields` (parsed import set through
`SourceGuard.haskellImports`, non-empty declaration slices checked before the forbidden-token scans) replace the
two source-text guards. From `core/`, `hostbootstrap-core-test` built clean under `-Werror`; the focused groups
`runtime dependency package` (17/17), `ReconcileSpec` (159/159), and `DocValidatorSpec` (39/39) passed, and
fourmolu check passes on the changed files.

#### Remaining Work

None.

### Sprint 24.9: Provider-domain package producer [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/test/ProviderBackendSpec.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Dependency.Internal`,
`HostBootstrap.Substrate.Provider.Backend` (2; cap 3)
**Sprint budget**: no new named contract and no consumer call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Register an invocation-only pending provider commitment and live service after exact action-local
provision-to-ready settlement; fixed-node `Chain` sequencing alone prevents a successor/descent from running
until the producer gate has been acknowledged.

#### Deliverables

- `Substrate.Provider.Backend` can register a pending provider-domain package only inside the action-local
  settled running-provider bracket. `StepAction` returns before `Chain.acknowledgeOutcome` durably commits the
  row, so package registration never claims that the journal is already committed.
- Canonical commitments bind the plan/resource/frame/backend origin, backend generation, producer operation and
  gate, action-local ready observation, package route, and bracket expiry; a key/generation/version tuple alone
  is insufficient. Provider Ready has no separate durable journal row.
- The backend registers a bounded fresh-reprobe closure under that commitment in the invocation-owned opaque
  live-service registry. The closure captures the strong backend and managed provider handle; neither enters
  the canonical package registry or generic execution carrier.
- The package-private bounded client route addresses only that service and commitment; it cannot expose a raw
  probe, backend command, closure, handle, journal writer, or caller-selected resource identity.
- The provider opener admits any node whose own resources or dependency prefix contain the provider key
  (`withNodeResourceOfKind`); it holds no executing-node or acknowledged-gate check. That the successor/descent
  opens the package only after `Chain` has acknowledged the producer gate is a property of `Chain`'s fixed node
  order alone. Retry converges on the exact package, a changed package or stale generation refuses, expiry
  refuses, and every fresh lifecycle invocation starts with empty registries. No separate journal-promotion API
  is introduced.

#### Validation

`ProviderBackendSpec` (`providerRuntimePackageCase`) and `LifecycleDependencySpec` cover pending registration,
opening, exact-retry convergence, changed-package and stale-generation refusal, nonce replay, expiry, and a
source-shape assertion that the package contains no handle; the package case opens within the producer's own
action and requires success, which is the documented consequence of sequencing-only ordering. The core host-static gate must pass. Module and 400-line budgets are checked before work;
any new type or adoption is split out.

Completed 2026-08-22: the focused provider backend gate passed 24/24, the existing package/domain suite and
hidden-import fixture cover exact opening and expiry boundaries, the governed-document validator passed as
part of the full gate, and the full core host-static gate passed all 2,395 tests under `-Werror`. No named
contract or consumer call site was added; the producer adds 113 significant production lines in its one
changed production module, within the two-module and 400-line caps.

#### Remaining Work

None. Exact settled Ready authority now publishes one pending provider package whose distinct hashes bind the
complete still-pending producer gate and action-local Ready call/observation. The paired service captures the
strong backend and managed handle only in the invocation-local live registry and accepts one fixed reprobe
request. Exact retries converge, canonical drift refuses, invalid gates fail before registration, and a new
carrier begins without either registry. `Chain` remains the sole owner of the later durable acknowledgment;
this producer introduces no promotion or consumer path.

### Sprint 24.9a: Exact carried ownership evidence [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Execution.Internal`, `HostBootstrap.Reconcile` (2; cap 3)
**Sprint budget**: no new named contract and no call-site adoption; at most 300 production Haskell lines.
Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Let a fixed typed successor recover the exact generic handle/ownership-receipt pair carried from authenticated
ownership evidence, without decoding a witness from stable bytes or adding provider knowledge to the neutral
execution carrier.

#### Deliverables

- The existing `CarriedResource` requires the already-validated ownership operation independently from its optional
  local settlement bytes; no receipt, managed handle, provider witness, or new named type enters the carrier.
- Authenticated child seeding transfers exact package resource/generation/operation evidence without attaching
  the parent frame's settlement, so the child can rebind ownership but cannot publish foreign settlement bytes.
- `Reconcile` alone can open one exact plan-admitted carried resource as a fresh lexical generic managed handle
  and matching `OwnershipReceipt`, binding key, generation, observation version, and ownership operation.
- A missing carried resource, a resource outside the node's exact dependency prefix, or an empty ownership
  operation refuses before the continuation. `pushCarriedResource` keeps at most one entry per key, so
  duplicate carriage cannot arise.
- Existing reporting and Chain publication APIs retain their prior shapes; stable bytes remain the canonical
  durable artifact and the added tuple field is invocation-local only.

#### Validation

`ReconcileSpec` (`assertExactResourceCarrier`) covers exact lexical opening, the foreign-key `Conflict`
(`outside:resource`), and the fresh-carrier `Failure`. The ownership operation is required by the carrier's
representation; no missing-operation constructor or test-only mint exists. Closure requires the empty-operation
case named under Remaining Work to exist and pass in `ReconcileSpec`, then the existing Chain and resource-record suites and the full core
host-static gate. The no-type/two-module/300-line budgets are checked before implementation.

Dated evidence, 2026-08-22: the focused reconciliation gate passed 66/66, including exact receipt
revalidation, foreign-key refusal, and fresh-carrier refusal; the full core host-static gate passed all 2,395
tests under `-Werror`, including Chain, resource-record, and governed-document validation. No named type or
call-site was added, and the two-module implementation remains well below the 300-line cap.

Dated evidence, 2026-12-03: `assertExactResourceCarrier` now also pushes `mintTransferredCarriedResource key 5 7 ""`
and asserts `Failure` whose detail begins `the carried ownership operation is empty`; the `ReconcileSpec` group passed
159 of 159.

#### Remaining Work

None.

### Sprint 24.10: Fresh provider dependency recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Reconcile.hs`,
`core/hostbootstrap-core/test/ProviderBackendSpec.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Dependency.Internal`,
`HostBootstrap.Substrate.Provider.Backend`, `HostBootstrap.Substrate.Provider.Reconcile` (3; cap 3)
**Sprint budget**: no new named contract and no project call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Open an exact provider package into a fresh lexical running dependency only after backend reprobe and ownership
evidence agree.

#### Deliverables

- The hidden provider-domain opener serves the fixed successor/descent after acknowledged producer sequencing;
  `withProviderRuntimeDependencyCoordinates` verifies plan, scope, resource, frame, backend origin, generation,
  route, and live expiry. The producer's journal and action-local ready commitments stay sealed in the package
  and are bound only through the package commitment that selects the live service; the opener does not compare
  them against anything the successor holds. The carried variant
  (`withCarriedProviderRuntimeDependencyCoordinates`) also leaves plan and origin to the authenticated carrier.
  The opener depends only on that sequencing and invents no provider-ready rows.
- It invokes the package-private fresh probe; the live provider service rechecks its still-owned handle against
  the real backend and returns only a sealed observation bound to the request nonce and commitment.
- `Substrate.Provider.Reconcile` combines that observation with the exact journaled ownership evidence and
  reconstructs a
  fresh `ManagedProviderHandle` and `RunningProviderDependency` only inside a lexical continuation.
- Neither successful canonical decoding nor successful backend reachability alone is enough. Missing provision
  or ready ownership, replay, wrong nonce, changed origin/generation, closed lifetime, or a mismatched resource
  refuses without yielding a dependency.
- The recovered witnesses cannot enter `RuntimeDependencyPackage`, `PlanExecutionPackage`, `CarriedResource`,
  stable bytes, config, environment, argv, or a return value that outlives the continuation.

#### Validation

`ProviderBackendSpec` (`providerRuntimePackageCase`) covers fresh success, same-nonce replay, and expiry
through `withFreshRunningProviderDependency`; `LifecycleDependencySpec` covers the pure coordinate opener; the
`EscapeFreshRunningProviderDependency` compile-fail fixture rejects escaping the witnesses. Closure requires the
`ProviderBackendSpec` refusal cases named under Remaining Work to exist and pass, then the core host-static
gate.

`openCarriedCoordinates` checks domain, scope, resource, frame, generation, route, and the exclusive expiry,
but `LifecycleDependencySpec` reaches only one provider-share success and one domain mismatch (a provider
package opened through the provider-share domain); the provider-domain carried opener has no case, so
dropping the expiry or generation `require` would let a child frame adopt an expired or superseded parent
provider package with the gate green. Closure also requires a `LifecycleDependencySpec` case, beside "every
commitment and the exclusive expiry are checked before opening", for each of
`withCarriedProviderRuntimeDependencyCoordinates` (over the provider package) and
`withCarriedProviderShareRuntimeDependencyCoordinates` (over the provider-share package): the matching
coordinates open and return the package's origin and route; and a wrong scope, resource, frame, generation
(`8` for `7`), and route, and `now` equal to the package's expiry, each return `Left` with exactly
`"runtime dependency scope mismatch"`, `"runtime dependency resource mismatch"`,
`"runtime dependency frame mismatch"`, `"runtime dependency generation mismatch"`,
`"runtime dependency route mismatch"`, and `"runtime dependency package is expired"`. All run under
`cabal test all` from `core/`. The module and 400-line budgets are checked first; any type or consumer adoption is split out.

Dated evidence, 2026-08-22: the focused provider backend gate passed 24/24; package/protocol-focused coverage
passed 26/26; the lexical non-escape compile-fail fixture passed; and the full core host-static gate passed all
2,396 tests under `-Werror`, including governed-document validation. No named contract or project call site was
added, and the three-module implementation remains below the 400-line cap.

#### Remaining Work

None. On 2026-12-03 `ProviderBackendSpec` covers `withFreshRunningProviderHandle` before the settlement is carried (the
`no settled managed resource has been carried` failure, no continuation), and with another route after it is carried;
"a fresh carrier with no registered provider package refuses both recovery openers" asserts
`the exact provider package is absent` from `withFreshRunningProviderHandle` and `withFreshCarriedRunningProviderDependency`;
"a fresh carrier with no registered share package refuses the carried share opener" asserts
`the exact provider share package is absent`; and `providerRuntimePackageCase` now also runs
`withFreshCarriedRunningProviderDependency` with a registered package and carried settlement and asserts the continuation
runs once. The changed-package registration refusal is the existing `stale` `Conflict` in that case. The
`LifecycleDependencySpec` case "carried openers check every coordinate and the exclusive expiry" asserts the open result
and each exact mismatch and expiry refusal for both carried openers. All passed.

### Sprint 24.10a: Exact Lima provider backend realization [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/test/ProviderBackendSpec.hs`
**Production modules**: `HostBootstrap.Substrate.Provider`,
`HostBootstrap.Substrate.Provider.Internal`, `HostBootstrap.Substrate.Provider.Backend` (3; cap 3)
**Sprint budget**: no new named contract and no project call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Realize the Apple host's closed Lima provider row through the same prepared provider backend vocabulary used
by exact resource settlement.

#### Deliverables

- Construction admits only an Apple-silicon `HostConfig`, the closed Lima provider value, a resolved Lima
  executable, one exact resource envelope, and absolute writable host/guest share paths.
- Semantic and realization fingerprints bind the VM identity, budget, share endpoints, and resolved tool; a
  changed term cannot reopen a package under another backend origin.
- Provisioning executes only the Lima row's closed launch effects, with exact absence/presence observations
  before and after mutation; readiness uses the row's bounded guest probe.
- A provider-bound Lima route admits only that VM and runs host-tool, guest, and provisioning-egress probes
  through the one host-command interpreter.
- Share observation requires the backend-retained host/guest endpoints and a live writable guest directory;
  it mints no independent mount mutation because Lima declares the share at VM creation.
- Forward stop/delete stay `Unsupported`; step-declared reverse remains the sole destructive Lima route.

#### Validation

`ProviderBackendSpec` covers host/provider/tool admission and exact budget/share fingerprint changes; provider
route suites cover the closed binding. The focused provider-backend group and complete core host-static gate
must pass under `--ghc-options=-Werror`. The zero-type/three-module/400-line budgets are checked before Done.

#### Remaining Work

None. Completed 2026-08-26 on aarch64 macOS: the focused provider-backend group passed 29/29, including Lima
admission and exact fingerprint changes, and the complete core host-static gate passed 2,462/2,462 under
`-Werror` in 433.14 seconds. The three-module implementation adds no named type or project call site and stays
below 400 production lines.

### Sprint 24.11: VM provider provision-to-ready adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one VM provider call-site adoption and no new named contract; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Adopt the exact VM provider resource through provision, ready settlement, and provider-package production.

#### Deliverables

- The VM topology consumes only the Sprint 24.5 provider declaration resolved at the VM target frame and the
  matching plan execution package/slice; no operation-name fallback or caller-built key is accepted.
- One demo call site selects the closed Incus or Lima strong backend, then prepares, runs, journals, and
  settles the provider reconciler under the exact budget and lifecycle bracket before any cluster or descent
  work begins.
- Action-local ready settlement proves the observed backend identity/generation and uses Sprint 24.9 to register
  an invocation-only pending provider package/service. Only the fixed later node reached after `Chain`
  acknowledges the producer gate may open it; failure, retry, or fresh invocation clears it.
- The package, not a managed/running witness, is installed in the interpretation-wide dependency registry for
  subsequent descent; failed or provisional runs install nothing and retain no package.
- This forward adopter writes the exact settled provider journal identity needed by Sprint 24.27's separate
  teardown/command adoption; it does not claim that a `TeardownAction` can consume `PlanExecutionPackage`.

#### Validation

`CommandsSpec` holds source guards over the one adopter (`runExactVmProvider`): stage ordering from prepared
gate through provider registration, the fixed route, both backend branches, and the absence of an
operation-name fallback; it does not run the adopter. Failure unwind and the provision/ready mismatch matrix
(foreign provider, replacement settlement) are owned by the lower provider suites
(`ProviderReconcileSpec`, `ProviderBackendSpec`). The demo host-static gate must pass. The one-adoption/module/line budgets are checked before implementation;
overflow is split before this call site lands.

The one adopter in `HostBootstrapDemo.Commands` receives the interpreter-supplied exact `StepExecution`,
selects the Incus or Lima strong backend without changing the lifecycle call shape, resolves only the
plan-owned provider resource at that execution's opaque operation key, and orders backend discovery,
provision call/settlement, managed Ready call/settlement, carried reverse identity, and pending dependency
package registration. Foreign, failed, and provisional branches return before registration; share,
cluster, and descent remain later in the action/chain. `CommandsSpec` pins both backend branches to this one
adopter and its fixed route, ordering, and no-fallback resource lookup. On 2026-08-26 the focused 61-case
`CommandsSpec` group passed under `--ghc-options=-Werror`.

#### Remaining Work

None. Completed 2026-08-26 on aarch64 macOS: `CommandsSpec` passed 61/61, the complete demo gate passed
145/145, and both the canonical and demo-linked core gates passed 2,462/2,462 under `-Werror`. Python quality
checks and all 231 Python tests also passed.

### Sprint 24.12: Direct provider reservation-to-ready adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one Direct provider call-site adoption and no new named contract; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Adopt the Direct lane's explicit current-frame provider reservation without pretending it is a VM deployment.

#### Deliverables

- The Direct topology consumes its own plan-declared `core:deploy-vm` provider reservation at the current
  metal frame and the matching exact direct-parent join; that shared provider operation denotes a Direct host
  reservation here and creates no VM resource.
- One demo call site prepares, runs, journals, and settles the Direct provider backend under its exact budget
  and lifecycle bracket before cluster work.
- Action-local ready settlement records Direct backend origin, generation, expected reservation outcome, and
  observation receipt, then registers the invocation-only pending package/service through Sprint 24.9; only the
  fixed later node reached after `Chain` acknowledges the producer gate may open it.
- The package enters only the interpretation-wide dependency registry. No raw host probe, pre-existing socket, generic
  resource key, or caller-supplied readiness boolean substitutes for the settled reservation.
- This forward adopter writes the exact settled Direct reservation journal identity for Sprint 24.27. Direct
  reverse can terminalize only that journal reservation; physical stop/delete are `Unsupported`, and neither
  this sprint nor teardown may claim or fabricate backend release.

#### Validation

`CommandsSpec` covers exact Direct success, absence of VM operations, package production, failure unwind, the
journal identity/static reverse-input projection required by Sprint 24.27, and mismatch refusals; it does not
claim physical reverse release. The demo host-static gate must pass. The one-adoption/module/line budgets are
checked before implementation; overflow is split before this call site lands.

Dated evidence, 2026-08-22: the Direct Linux GPU provider action receives its exact interpreter-supplied
`StepExecution`. Its adopter in `HostBootstrapDemo.Commands` resolves only the current-frame
plan-owned provider resource at that execution's opaque operation key, admits the canonical project root and
configured base-image egress through `mkDirectHostBackendSpec`, and orders reservation provision, managed
Ready, carried reverse identity (`carryCreatedRunningProviderSettlement`, which records phase `running` with
adapter `demo-direct-provider-v1`), and pending Direct package registration.
The separate following `core:build-image` action consumes that reservation before it performs CUDA and
project-image construction; nvkind work and descent remain later. Direct
foreign/failure/provisional paths return before package registration, and the implementation adds no VM
resource, physical reverse claim, or named contract. The one-adoption, one-module, and 400-line budgets hold.
`CommandsSpec` pins the exact current-frame callsite, full ordering, pre-CUDA placement, fixed Direct route,
and absence of operation-name fallback; its existing topology test proves the Direct plan has a current-frame
provider declaration and no VM provider resource, while lower backend suites retain root/egress/mismatch and
failure matrices. The canonical demo host-static gate passed all 130 demo tests and its linked core gate passed
all 2,396 core tests under `-Werror`. Live Direct acceptance remains Sprint 24.30.

#### Remaining Work

None.

### Sprint 24.13: Copy-source managed-share adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one copy-source share call-site adoption and no new named contract; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Insert the real writable durable copy-source share between the VM provider and container descent, with its
managed handle kept lexical for the immediately nested guest-alias action.

#### Deliverables

- VM/container topology includes the exact plan-declared `copySourceStep` between the settled VM provider and
  child descent; Direct topology has no share or alias step.
- One demo call site opens the fresh provider dependency through the selected Incus or Lima strong backend,
  prepares the exact copy-source resource, reconciles its share, journals ownership, and settles the backend
  observation before descent.
- The writable source is the canonical host durable root and its unchanged absolute guest target is the
  admitted selected-edge target; image, arguments, remove policy, socket, target, read-only flag, and config
  remain unchanged.
- The `ManagedProviderShareHandle` value exists only inside this call site's lexical continuation; no handle
  value enters `CarriedResource`, either execution package, or plan/config bytes. After alias success the
  action carries the share's `provisioned` ownership settlement (`carryProviderShareSettlement`, adapter
  `demo-provider-share-v1`) and registers a `provider-share` runtime-dependency package
  (`registerProviderShareDependencyPackage`), so the share's key, generation, and receipt reach the child frame
  as Sprint 24.31 designs, where a fresh nonce-bound reprobe rebinds them.
- The continuation remains open around Sprint 24.14's alias reconciliation inside this same copy-source action,
  then settles and closes before returning to `Chain` for selected container descent; failure unwinds the share
  and yields no reusable handle or receipt authority.

#### Validation

`CommandsSpec` case `copy-source keeps the exact writable share lexical before VM descent` covers exact stage
ordering, source/target identity, route preservation, Direct-lane absence, and source-shape/non-escape guards
by source offsets and plan topology; no case exercises a failure unwind. The demo host-static gate must pass.
The one-adoption/module/line budgets are checked before implementation; overflow is split rather than moving a
handle across a node.

The VM topology contains one exact `copy-source` node after `deploy-vm` and before the VM descent; Direct
contains none. The shared Incus/Lima action freshly opens the producer's package-bound Running provider,
resolves only its own `DurableShareResource`, prepares with the fresh backend reprobe, reconciles and settles
the exact share, and keeps the managed provider/share handles lexical through mount validation and the nested
alias action. Incus may attach and restart; Lima proves the writable create-time mount retained by its exact
backend. Failure, foreign settlement, replay, and package mismatch return before the continuation can complete;
the handle value stays lexical, and only the settlement and `provider-share` package cross to the child.
Dated evidence, 2026-08-26 on aarch64 macOS: the shared Incus/Lima lexical adopter passed the 61-case focused
`CommandsSpec`, complete 145-case demo gate, and both 2,462-case core gates under `-Werror`.

Closure requires two `CommandsSpec` cases to exist and pass in `cabal test hostbootstrap-demo-test` from
`demo/`, followed by the demo host-static gate: the case `copy-source keeps the exact writable share lexical
before VM descent` with its source slice bounded to the `runExactVmShare` body and the single-carriage
assertions named under Remaining Work, and a new case `dependencyLifetime adds the 1024-version lease or
refuses overflow` holding the rows `dependencyLifetime 0 == Right 1024`,
`dependencyLifetime (maxBound - 1024) == Right maxBound`, and
`dependencyLifetime (maxBound - 1023) == Left "dependency lifetime overflows"`.

Dated evidence, 2026-12-03: the `CommandsSpec` copy-source case now bounds `adopterSource` to the `runExactVmShare` body and asserts
`carryProviderShareSettlement` occurs once with `registerProviderShareDependencyPackage` and the readiness route after it.
`dependencyLifetime` is exported from `Commands.hs` and used at the cluster, shared provider-readiness (reached by both the VM
and Direct lanes, so one `provider reconcile: ` prefix) and copy-source registration sites, each failing before any
registration effect; the case `dependencyLifetime adds the 1024-version lease or refuses overflow` passed with the demo suite
(180 of 180).

#### Remaining Work

None.

### Sprint 24.14: Lexically nested guest-alias adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one guest-alias call-site adoption and no new named contract; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`,
`documents/operations/demo_runbook.md`

#### Objective

Reconcile the VM guest alias while the exact provider and share handles are simultaneously live in the one
copy-source action.

#### Deliverables

- The sole demo alias call is inserted inside Sprint 24.13's managed-share continuation, so the freshly opened
  provider handle and exact share handle coexist lexically in the same action.
- `reconcileNodeGuestAlias` receives the exact plan-declared provider, share, alias, and target identity; it
  cannot reconstruct either handle from `CarriedResource`, a receipt, or a later execution node.
- Alias settlement completes inside the share continuation before that action returns; only then may `Chain`
  continue to selected container descent. No managed share handle remains open across the later descent node.
- Direct topology proves the alias action absent, and VM topology refuses missing share settlement, wrong
  provider origin, wrong durable source/target, replay, or a closed provider/share bracket.
- The existing partial alias/projector work remains mutable and does not make this sprint Done; no compatibility
  export, demo-local handle constructor, or cross-node handle carrier is permitted.

#### Validation

`CommandsSpec` covers lexical nesting, ordering, the settled journal transition/static reverse input required by
Sprint 24.27, Direct absence, mismatch refusal, and non-escape source guards; reverse adoption itself remains
24.27. The demo host-static gate must pass. The one-adoption/module/line budgets are checked before the call-site
work is completed; overflow is split without separating share from alias.

On 2026-08-22 `copy-source` began declaring its exact `core:copy-source/guest-alias` projection and the Incus
managed-share continuation replaced the compatibility mintDurableAlias call with the lower exact alias
reconciler. Fresh recovery now rebinds erased carrier evidence to the exact planned provider identity before
opening its rank-2 backend/provider continuation; that planned provider, its managed Running handle, the exact
planned/managed share pair, stable alias path, unchanged provider-selected target, and live mount probe enter
`reconcileNodeGuestAlias` together. Provider-bound capability discovery and strong-alias narrowing occur inside
the share settlement continuation, and alias settlement completes before it returns to `Chain`; neither handle
can reach the descent node or a carrier. Direct declares neither copy-source nor the alias projection. This adds
no named contract and remains one call-site adoption in one demo production module under 400 lines.
`CommandsSpec` pins the projection, target, lexical nesting, exact reconciler route, Direct absence, and removal
of the compatibility mutator; the lower alias suite retains the complete origin/source/target/replay/closed-
bracket mismatch matrix. The demo gate passed all 132 tests and the complete core host-static gate passed all
2,396 tests under `-Werror`.

#### Remaining Work

None.

### Sprint 24.15: Canonical provider-package wire vocabulary [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Protocol.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`
**Production modules**: `HostBootstrap.Handoff`, `HostBootstrap.Handoff.Protocol`,
`HostBootstrap.Lifecycle.Dependency.Internal` (3; cap 3)
**Sprint budget**: no new named contract and no call-site adoption; at most 400 production Haskell lines. Split
before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Define the canonical provider-package commitment and reprobe request/response bytes carried by the existing
authenticated handoff protocol, without encoding a closure or runtime witness.

#### Deliverables

- Closed protocol tags encode the provider domain, exact canonical package commitments, bounded request nonce,
  observation result, refusal reason, and expiry; unknown tags and noncanonical encodings fail closed.
- Wire bytes never encode a closure, backend command, `ManagedProviderHandle`, `ManagedProviderShareHandle`,
  `RunningProviderDependency`, `ClusterReadiness`, journal writer, receipt authority, or reusable secret.
- No live-service closure ever enters the package or encoder. A receiver can construct only the hidden bounded
  client route supplied by Sprints 24.17–24.18 after authenticated admission, never deserialize executable code.
- Request and response bytes bind the Handoff route, plan, scope, resource, frame, backend origin, generation,
  journal/ready commitments, request nonce, and Process invocation lifetime.
- Canonical round trips preserve exactly the committed fields; wrong domain, duplicate fields, trailing bytes,
  oversized input, changed binding, replayed nonce, or expired lifetime is an explicit protocol refusal.

#### Validation

`HandoffSpec` and `LifecycleDependencySpec` cover canonical golden bytes, round trips, all malformed or
forbidden cases, and a source guard excluding witness serialization. The core host-static gate must pass. The
module and 400-line budgets are checked before implementation; any new type or adoption is split out.

Closure requires the refusal cases named under Remaining Work to exist and pass under `cabal test all` from
`core/`, each asserting its exact refusal text, followed by the core host-static gate.

On 2026-08-22 the provider-package codec gained its closed provider/cluster domain decoder, exact twelve-field
canonical re-render check, 64-KiB package bound, and 128-KiB request/response bound. The authenticated handoff
vocabulary gained the three closed singleton-field tags and a raw-byte facade for package, request, success,
and explicit-refusal frames; it deliberately adds neither a state-machine adoption nor a named contract.
`LifecycleDependencySpec` passed all 6 focused tests covering exact golden bytes, round trips, malformed and
noncanonical fields, changed commitments, replay, empty refusal, oversize, and the forbidden-witness source
guard. `HandoffSpec` passed all 108 tests including facade framing, duplicate fields, changed nonce, and the
closed-tag source guard. The three production modules remained within the 400-line sprint budget (56
significant lines in `HostBootstrap.Handoff`, 15 in `HostBootstrap.Handoff.Protocol`, and the bounded codec
addition in `HostBootstrap.Lifecycle.Dependency.Internal`), with no call-site adoption. The complete core
host-static gate passed all 2,399 tests under `-Werror` on `linux-cpu`.

Dated evidence, 2026-12-03: the `LifecycleDependencySpec` case "bundle and package decoders name each canonical refusal"
asserts the named message for the bundle decoder's empty, 17-package, `v2` domain, zero-padded length and over-512-KiB
inputs, the package decoder's `v2` version, `other` domain, over-64-KiB frame, missing delimiter, truncated frame and
invalid UTF-8, the chart-request decoder's over-256-KiB frame, and the encoder's empty and 17-package refusals. The
`HandoffSpec` case "provider dependency fields are canonical data-only handoff payloads" now asserts the exact `... field
count differs` refusal for zero-field and two-field input to each of the five named functions. Both passed. The bundle
encoder's byte-size refusal is not separately tested: every field is bounded at 4,096 bytes and a package at 64 KiB, so
sixteen admitted packages total well under the 512 KiB bound and no valid input reaches it.

#### Remaining Work

None.

### Sprint 24.16: Caller-free provider reprobe service kernel [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Protocol.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Production modules**: `HostBootstrap.Handoff`, `HostBootstrap.Handoff.Protocol`,
`HostBootstrap.Handoff.Relay` (3; cap 3)
**Sprint budget**: no new named contract and no call-site adoption; at most 400 production Haskell lines. Split
before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Define the caller-free provider reprobe service kernel for the root or parent that owns the real provider
backend; installation in the Process bracket belongs to Sprint 24.17.

#### Deliverables

- A caller-free kernel accepts an already-authenticated bounded request plus a lexical live provider probe and
  returns a canonical response; this sprint installs no service and imports no future `Handoff.Process`.
- Each request is authenticated against the exact admitted handoff binding, route, invocation generation,
  package commitment, request nonce, and the journaled provision-plus-ready evidence before backend access.
- The owning root/parent performs the real backend probe locally through `probeRunningProvider`, which
  observes the Direct, Incus, and guest-VM backends (the guest-VM row serves both Lima and WSL2); a child is
  never asked to discover host tools or treat channel reachability as provider readiness.
- A response is canonical, nonce-bound, origin/generation-bound, single-request evidence only. It conveys no
  handle, reusable probe authority, HMAC key, journal writer, or capability that survives the duplex bracket.
- Wrong route, commitment, ownership evidence, generation, nonce, backend identity, replay, timeout, or closed
  provider produces an authenticated refusal and no fresh dependency.

#### Validation

`HandoffSpec` and `RecursiveLifecycleSpec` use real local duplex fixtures and fake backend observations to cover live
success, all binding/lifetime/refusal cases, and non-export of backend authority. The core host-static gate must
pass. The one-adoption/module/line budgets are checked before implementation; overflow is split. Closure
requires the capacity and package-domain cases named under Remaining Work to exist and pass under
`cabal test all` from `core/`, followed by the core host-static gate.

On 2026-08-22 the caller-free kernel began opening every provider package coordinate and its exclusive
lifetime before backend access, atomically consuming one of at most 64 bracket-local nonces, and bounding the
lexical observation to 100 milliseconds. Exact-generation observations produce canonical success fields; replay,
capacity exhaustion, timeout, provider closure/refusal, and generation change produce canonical nonce-bound
refusals, while malformed or mismatched requests never reach the probe. The continuation receives only a
byte-field handler and the kernel installs no Process endpoint, exports no backend authority, adds no named
contract, and adopts no call site. `HandoffSpec` passed all 109 tests, including success, route mismatch,
single-use replay, closure, changed generation, timeout, and sealed ownership; `RecursiveLifecycleSpec` passed
all 6 real-process/local-kernel cases with a fake exact-generation observation. The implementation touched the
three declared production modules and added 62 significant facade lines plus a small Relay alias, remaining
well below 400 production lines. The complete core host-static gate passed all 2,401 tests under `-Werror` on
`linux-cpu` in 157.01 seconds.

Dated evidence, 2026-12-03: the `HandoffSpec` case "the provider reprobe kernel stops at its request limit and the endpoints
refuse foreign domains" drives 65 distinct nonces through `withProviderDependencyReprobeKernel`, asserts the 65th answers
`provider dependency probe request limit was reached` with the probe counter at 64, and asserts
`provider dependency package domain mismatch` for a `provider-share` package at
`withAuthenticatedProviderDependencyProbeRequest` and `carried provider dependency package domain mismatch` for a
`cluster` package at `providerDependencyProbeRequestFromFields`; it passed.

#### Remaining Work

None.

### Sprint 24.17: Keyless multi-hop reprobe relay and child client [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver/Internal.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/PassPureAsEndpointContinuation.hs`
**Production modules**: `HostBootstrap.Handoff.Relay`, `HostBootstrap.Handoff.Receiver`,
`HostBootstrap.Handoff.Process` (3; cap 3); the closure also touched `HostBootstrap.Handoff` (two exported
bound helpers) and `HostBootstrap.Handoff.Receiver.Internal` (the edge's client flag), which the declared
three did not list
**Sprint budget**: one Process-owned service installation and no new named contract; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Relay exact reprobe frames across nested live Process duplexes without distributing root authentication keys or
allowing an intermediate frame to reinterpret them.

#### Deliverables

- The production carrier path (`withCarriedProviderDependencyFromCarrierKernel`, through
  `withCarriedProviderDependencyForwardLifecycleChildProcess`) is the one internal installation: it places every
  registered `provider` and `provider-share` service behind a bracket-scoped duplex endpoint inside the live
  `Handoff.Process` exchange, and closing either bracket irreversibly closes service and clients. Each request
  through that endpoint holds Sprint 24.16's kernel bounds: at most 64 bracket-local nonces, a probe deadline
  at the owning endpoint, and a canonical nonce-bound refusal (`renderRuntimeDependencyProbeRefusal`) for
  replay, capacity, timeout, and probe failure.
- An intermediate parent validates only its immediate transport framing and relays the exact canonical payload
  bytes toward the owning root/parent and back; it receives no root key, handle, or authority to mint a result.
  It waits for the upstream answer without a timeout of its own, as `relayRootedLifecycle` does, so no framed
  read on the parent channel is interrupted part way. The time bound is the owning endpoint's.
- The child-side hidden client binds each fresh nonce to the admitted immediate-edge route and invocation
  lifetime, accepts exactly one matching authenticated response, and exposes only package-private probe output.
  A parent refusal carrying the edge's request identity reaches the caller as `ReceiverRefusedByParent` with
  the parent's code and detail.
- The child client (`withProviderDependencyClientKernel`) is open only while its edge is live: it shares one
  per-edge liveness flag with `sendReport`, so a call after the terminal report is delivered, or a second
  call while one is in flight on the same edge, refuses without sending a frame. The endpoint installer
  (`withProviderDependencyReprobeEndpointKernel`) fixes its continuation's result to `Either Text ()`, so the
  installed `BrokerLink` cannot be returned out of the Process exchange that owns it.
- Relay depth, frame size, deadline, outstanding request count, and response count are bounded; cross-route
  substitution, reflection, duplicate response, late response, truncation, or unknown tag fails closed.
- No alternate socket, environment variable, argv term, config field, durable file, generic carrier, or
  caller-supplied executable can become a reprobe channel or long-lived authority.

#### Validation

`HandoffSpec` and `RecursiveLifecycleSpec` cover one-hop and multi-hop success, keylessness, bounds, close
races, replay/reflection/substitution refusal, and absence of alternate channels. Closure requires the
behavioural production-path, edge-liveness, and compile-fail cases named under Remaining Work to exist and pass
in `HandoffSpec`, `RecursiveLifecycleSpec`, and `CompileFailSpec` under `cabal test all` from `core/`, then the
core host-static gate. The module and 400-line budgets are checked before implementation; any new type or adoption
is split.

Dated evidence, 2026-08-22: a record-narrowed `BrokerLink` endpoint sits inside the existing forward
child-process exchange, and root links refuse without that lexical installation. An admitted child's hidden
receiver client uses only its retained channel
and request identity, permits one outstanding request, consumes at most 64 nonces, and accepts exactly the
closed matching response before the package codec verifies commitment, nonce, and outcome. Each intermediate
link forwards the exact field list through its authenticated parent channel, with a one-second upstream
deadline; it receives no endpoint authority or result constructor. The implementation adds no named contract,
socket, environment/config/argv/file route, generic carrier, or call-site adoption and stays within the three
declared modules and 400-line budget. `HandoffSpec` passed all 110 cases, including the live kernel matrix and
static one-hop/multi-hop route, keylessness, endpoint lifetime, bounds, and alternate-channel ownership; the
existing 6-case `RecursiveLifecycleSpec` retained its real two-boundary topology and exact fake observation
fixture. The complete core host-static gate passed all 2,402 tests under `-Werror` on `linux-cpu` in 155.88
seconds.

Dated evidence, 2026-12-07: the production carrier endpoint is now `providerDependencyCarrierEndpointKernel`
(`HostBootstrap.Handoff.Relay`), built by `withCarriedProviderDependencyForwardLifecycleChildProcess` before it installs
the endpoint inside the live exchange. It spends one nonce per request through `consumeProviderProbeNonce`, runs the
retained service under `providerProbeMicros`, and answers replay, the 65th distinct nonce, timeout, and a service `Left`
through the matched package's canonical nonce-bound refusal; both bound helpers are exported from `HostBootstrap.Handoff`
rather than restated. withProviderDependencyForwardLifecycleChildProcess and
withProviderDependencyReprobeServiceKernel and their exports are deleted, as is the relay's own deadline
(providerRelayMicros), so an intermediate parent waits for the owner's answer. `withProviderDependencyReprobeEndpointKernel`
now takes a continuation returning `IO (Either Text ())`. The receiver already mapped a `RefusedTag` to
`ReceiverRefusedByParent` before its tag check; the case below now pins it. The hidden client claims one per-edge flag
(`ReceivedEdgeClient`) that the terminal report closes before it sends, and a closed or busy edge refuses without a
frame. Passing: the `HandoffSpec` cases "the carrier endpoint refuses unregistered, ambiguous, and altered requests before
any service runs" (single, unregistered, ambiguous, and altered requests, with the service counter unchanged), "the
carrier endpoint holds the probe deadline, replay, capacity, and canonical refusal bounds", "a reprobe answered after 1.2
seconds crosses an intermediate hop and the next request still succeeds" (a real receiver process as the hop and another
as the grandchild, the root answering the first request after 1.2 seconds), "the provider client is open only while its
edge is live and sends no frame once closed or busy" (the scripted parent reads the terminal report as the next frame
after one probe, so neither the nested call nor the call after `sendReport` sent a `ProviderDependencyPackageTag`), and
"a parent refusal of the package announcement or of a probe reaches the client with its code and detail"; the
`CompileFailSpec` fixture `PassPureAsEndpointContinuation.hs` fails to type-check with "Couldn't match type:
BrokerLink scope generation with: Either Text ()". These cases live in `HandoffSpec`, whose scripted parent and real
isolated receiver process are the real two-process duplex, instead of in `RecursiveLifecycleSpec`. `HandoffSpec` passed
all 261 cases, `RecursiveLifecycleSpec` all 38, and `ChainSpec` all 67 under `-Werror` on `linux-cpu`; the `demo/`
suite passed all 275 cases against the changed core.

#### Remaining Work

None.

### Sprint 24.18: Authenticated child package admission [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Chain.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/ChainSpec.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`
**Production modules**: `HostBootstrap.Handoff.Process`, `HostBootstrap.Command.Child`,
`HostBootstrap.Chain` (3; cap 3); the change landed in `HostBootstrap.Command.Child`,
`HostBootstrap.Handoff.Receiver`, and `HostBootstrap.Lifecycle.Dependency.Internal` (three read-only package accessors),
and left `HostBootstrap.Chain` untouched. The plan-lineage binding below changed further modules (listed in
its dated evidence), so the three-module cap did not hold for that correction and is recorded as exceeded
**Sprint budget**: one authenticated child-descent call-site adoption and no new named contract; at most 400
production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Admit and seed the canonical provider package only after authenticated child descent; fresh parent-serviced
provider opening remains inside Sprint 24.23's cluster action.

#### Deliverables

- One child-descent call site accepts provider-package bytes only after Phase 17 authenticates the child plan,
  canonical config, immediate selected topology edge, `HandoffBindingInput`, invocation, and live Process route.
- Admission decodes each canonical package, requires the provider or provider-share domain, and before the frame
  executor opens checks its plan commitment against the parent plan digest and its frame against the parent
  frame that the edge's `VerifiedHandoff` binds, its scope against the edge's authenticated root scope, and its
  resource against the dependency keys of the admitted child plan's local nodes. Only then does it install the
  package with the Sprint 24.17 hidden client into the interpretation-wide registry shared by all child
  `StepRuntime`s; no running witness is seeded.
- This adoption stops after canonical package admission and client attachment. It never calls the provider
  opener or produces a `RunningProviderDependency`; Sprint 24.23 owns that fresh lexical refinement.
- The child cannot select a host executable, backend command, probe route, or SelfRef, and no Managed/Running/
  Readiness witness, key, or raw channel enters plan bytes, config, environment, argv, or a carrier.
- Wrong ancestry edge, child-local plan/config digest, package commitment, binding, nonce, generation, replay,
  timeout, or closed duplex refuses before cluster preparation and unwinds the descent bracket.

#### Validation

The sprint closes when these behavioural cases exist and pass in the core host-static gate:

- `RecursiveLifecycleSpec` drives `withProviderDependencyClientKernel` over a real two-process duplex and asserts
  `ReceiverDeclined` for a second request while one is outstanding, a replayed `(package, nonce)` pair, a request
  past `providerClientRequestLimit`, and a package not in the admitted set, plus `ReceiverWrongEdge` for a
  response or package announcement carrying another request identity and `ReceiverProtocolFailure` for a closed
  duplex.
- `RecursiveLifecycleSpec` sends a provider package whose plan commitment, frame, scope, or resource differs from
  the authenticated edge and child plan, and a cluster-domain package, and asserts that each child descent refuses
  before the frame executor runs any local node.
- `ChainSpec` keeps its package-only seed/no-witness source guard; a source guard is not counted as refusal
  coverage.

The one-adoption/module/line budgets are checked before implementation; any overflow is split.

On 2026-08-22 the one forward-child descent adoption queried the already authenticated edge for its
parent-selected provider package on every child descent, whatever the local plan's dependencies. The query
carries no candidate package; Relay returns the Process endpoint's exact canonical package or explicit
absence. A present provider-domain package is registered in the child's invocation-wide `ResourceCarrier`,
and the hidden nonce client is attached in its distinct live-service registry before the frame executor opens.
Every local `StepRuntime` shares that carrier, and deeper descents forward the same canonical package and fixed
service. Admission performs no probe and names no `RunningProviderDependency`, managed provider/share handle,
or cluster-readiness witness. `ChainSpec` passed all 44 cases including the package-only seed/no-witness source
proof, `HandoffSpec` passed all 110 bounded transport cases, and `RecursiveLifecycleSpec` passed all 6 real
two-process-boundary cases including explicit package absence. The three declared production modules remained
within the no-new-contract and 400-line sprint budget, and the child owner remained below its pre-existing
two-split 800-significant-line ceiling. The complete core host-static gate passed all 2,403 tests under
`-Werror` on `linux-cpu` in 160.83 seconds.

Dated evidence, 2026-12-07: `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs` `openFrame` now checks every admitted package through
`requireProviderDependencyPackageAdmissionKernel` before `seedProviderDependencyCarrierKernel` and before the frame
executor opens, and returns `ReceiverDeclined` with a message naming the first mismatched field: the domain, the
plan commitment against `handoffPlanRevision` of the edge's handoff, the scope against the edge's authenticated root
scope (`production`, or `harness:` and the capsule's run), the frame, and the resource against the dependency keys of the
nodes placed in the child's frame or below it. The frame check admits the edge's parent frame or any ancestor of it
in the plan topology, not only the parent frame itself: a package forwarded through a second descent keeps its
producer's frame, so an exact parent-frame equality would refuse every grandchild. The seeding function and the admission
check moved from `core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs` to `HostBootstrap.Handoff.Receiver`, because `Process` is a hidden module no test
component can import; `Process` keeps only the carrier endpoint. Passing in `HandoffSpec`: "child package admission
names each field that differs from the authenticated edge" (plan, frame, scope, resource, a resource outside the child's
subtree, a cluster package, a provider-share package, and a pass-through frame), "seeding refuses a cluster package and
carries a provider package without settlement" (no carried resource for the cluster package; key, generation 7, and
ownership operation with `carriedResourceSettlement` `Nothing` for the provider package), and the scripted-parent cases
over a real isolated receiver process: "the provider client stops at its request limit without sending a frame",
"a second provider request while one is outstanding is declined without a frame", "the provider client is open only
while its edge is live and sends no frame once closed or busy" (replay and not-admitted package, each
`ReceiverDeclined`), "a package announcement or probe response under another request identity is a wrong edge"
(`ReceiverWrongEdge`), and "a closed duplex fails the provider client with a protocol failure"
(`ReceiverProtocolFailure`). `ChainSpec` keeps its package-only seed/no-witness guard, retargeted at the `Receiver`
source, and adds an ordering check that admission precedes seeding and the executor. `HandoffSpec` passed all 261 cases,
`RecursiveLifecycleSpec` all 38, and `ChainSpec` all 67 under `-Werror` on `linux-cpu`.

Dated evidence, 2026-12-07 (live descent): `RecursiveLifecycleSpec` now carries the group "a live child descent refuses
a foreign provider package before any local node runs" with the cases "a provider package with another plan is refused
by the descent", "a provider package with another scope is refused by the descent", "a provider package with another
frame is refused by the descent", and "a provider package with another resource is refused by the descent". No
production seam was added: the fixture's root node registers the package in its own invocation carrier through the
execution internals the test component already imports, and the production descent forwards it unchanged. Each case
first runs the fixture `up` once to record the plan digest the VM child binds, runs `destroy`, then runs `up` again
with a package that differs from an admissible one in the named field only (the plan case keeps the root's own
digest). Each asserts a non-zero exit, that the child's refusal names the exact field (`names another plan
commitment`, `names another authenticated scope`, `names a frame outside the authenticated edge's ancestry`, `names a
resource no admitted local node depends on`), and that the `forward-frames` marker every child node writes when it runs is
absent, so no local node ran. The family count in `CoverageManifest` moved from 36 to 40 cases and from 33 to 37 row cases for
the four additions. `RecursiveLifecycleSpec` passed all 42 cases (38 before, plus these 4) under `-Werror` on `linux-cpu`.

Dated evidence, 2026-12-07 (plan-lineage binding): the defect recorded by the earlier evidence was real. `openFrame`
compared a package's plan commitment with `handoffPlanRevision`, which is the child plan's own digest, while a producer
stamps `stepExecutionPlanDigest` of its own frame, and each frame's digest covers its own root and config digest, so a
genuine parent-produced package was refused at the first descent. The `HandoffSpec` fixtures hid it by using one plan
string on both sides. The binding now carries the exact relation: `HandoffBindingInput` and the signed
`HandoffBinding` gain `requestedParentLineage`/`handoffParentLineage`, every frame from the root through the parent,
root first, each paired with the digest of the plan that frame executes. It is rendered as the last field of both wires,
compared by `sameLifecycleEdge` and by the route refinement against the opening request,
and derived from the catalog's own admitted plans by the new `rootedPlanCatalogLineageKernel` for the root's edges. A
forwarding frame extends the lineage it received with its own `(frame, digest)` pair for its nested edge, and the
root's `admitEdge` still demands byte equality between that request and its own catalog package, so a frame cannot
claim a lineage the root does not hold. Admission (`requireProviderDependencyPackageAdmissionKernel`) now takes the
lineage in place of one plan digest: the lineage must end at the edge's parent frame, the package frame must be a
lineage frame, and the pair `(package frame, package plan)` must be in the lineage, so the commitment is an exact pair
match, neither a prefix match nor skipped. Forwarding is filtered by the same rule on the sending side: a live
positive descent exposed that a parent forwarded every carrier package, so a grandchild refused a package none of its
nodes depend on; `withCarriedProviderDependencyFromCarrierKernel` now carries only packages whose resource a node under
the child depends on (`subtreeDependencyKeysKernel`, shared with admission). Production modules touched beyond the three
declared: `HostBootstrap.Handoff` (`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`),
`HostBootstrap.Lifecycle.RootedPlan`, `HostBootstrap.ProjectPlan.Handoff.Internal`,
`HostBootstrap.ProjectPlan.Projection.Internal`, `HostBootstrap.Teardown.Internal`, `HostBootstrap.Lifecycle.Recovery`,
`HostBootstrap.Command.LifecycleEntry` (the cap was exceeded and is not split into a later sprint because the binding
field must change in one commit with its only consumer). The child owner `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`
now measures 818 significant lines across its three measured sections, past the former 800-line two-split ceiling, and the
source case that pinned it now names three coherent splits (below 1200).

Tests, all under `-Werror` on `linux-cpu`: the `HandoffSpec` case "child package admission names each field that differs from
the authenticated edge" now uses a different digest per lineage frame and asserts that the parent's plan on the ancestor's
frame, the ancestor's plan on the parent's frame, the child's own plan, and an unknown plan each refuse with `names another
plan commitment`, plus an empty lineage and one that does not end at the parent frame; "the parent lineage round-trips
through the request and the signed binding and refuses malformed pairs" is new; "route refinement compares all thirteen
coordinates after canonical decoding" gained the lineage coordinate. `RecursiveLifecycleSpec` now has "a provider package
stamped by the parent frame is admitted by the descent": the root registers a package stamped with its own frame's plan
digest, the production scope, its own frame, and `project:root`; the real root, VM, and container processes all succeed,
and each descendant node records that its carrier holds exactly `project:root`, so the container also admitted the same
canonical package through a second descent under a two-pair lineage. The forged cases "a provider package with another
plan is refused by the descent" (the VM frame's real digest named on the root frame), "a provider package with another scope
is refused by the descent", and "a provider package with another frame is refused by the descent" still refuse before any
child node runs. The live resource case could not stay: a sending frame now forwards no package a child has no node for,
so "a provider package no descendant depends on is not forwarded by the descent" asserts that the descent succeeds and
both descendants see no package; the child-side resource refusal stays covered by the `HandoffSpec` admission case above.
A cluster-domain package cannot be sent through a live descent, because the carrier forwards only provider and
provider-share packages, and its refusal is covered by the same `HandoffSpec` admission case alone. `HandoffSpec` passed all
262 cases, `ChainSpec` all 67, `RecursiveLifecycleSpec` all 41 (family count in `CoverageManifest` moved to 41 cases and 38
row cases), the `indexed project-plan foundation` group all 152, `TeardownSpec` all 112, `SchemaSpec` all 60, and the 157
handoff, binding, catalog, immediate-target, and receiver compile-fail boundaries. The earlier live-descent evidence above
describes the superseded plan and resource cases.

#### Remaining Work

None.

### Sprint 24.19: Exact rendered cluster config and exposure intent [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/ClusterConfig.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/test/ClusterConfigSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.ClusterConfig`, `HostBootstrapDemo.Config`,
`HostBootstrapDemo.Commands` (3; cap 3)
**Sprint budget**: no new named contract and no lifecycle call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`,
`documents/operations/demo_runbook.md`

#### Objective

Render exact canonical Kind/nvkind configuration and semantic exposure intent from digest-matched plan
metadata before any cluster backend is selected.

#### Deliverables

- The pure demo renderer `renderExactClusterConfig` consumes Sprint 24.7's exact cluster slice, the finalized
  config projection, and one declared Docker-visible host data path, verifies the retained config digest, and
  emits canonical bytes plus their digest and deterministic state/config paths. The host data path is the fixed
  `durableDockerHostPath` on the VM lane. On the Direct lane the cluster action reads it from Docker's inspection
  of the project container's durable mount (`discoverDirectDockerHostDataPath`), so Direct bytes depend on that
  observation as well as on plan metadata.
- The closed driver value selects only Kind or nvkind rendering; driver-specific node, mount, accelerator,
  network, and kubeconfig fields are total and unknown driver text is unrepresentable.
- The projection declares a closed set of service identities, protocols, and stable cluster-internal targets.
  Canonical Kind/nvkind bytes contain no host-side port number or `extraPortMappings`; host publication is a
  later owned runtime result rather than configuration.
- The VM/container render preserves the selected writable durable target and cluster topology, while Direct
  rendering contains no VM/share/alias fiction; both retain the same exact cluster resource identity.
- Canonical output is a fixed-order rendering. `requireCanonicalPath` refuses a durable target or Docker-visible
  path that is relative, not `Posix.normalise`-canonical, or contains a `..`, `.`, or empty segment;
  `verifyExactClusterConfig` refuses noncanonical or extended bytes; digest or slice disagreement refuses.
  Symlink and file-identity checks are intentionally deferred to the later IO backend under its lock.

#### Validation

`ClusterConfigSpec` covers Kind/nvkind golden output, both topologies, exact semantic targets, absence of
host-port rendering, digest agreement, slice refusal, and noncanonical-byte refusal; `CommandsSpec` pins the
committed configs' absence of `extraPortMappings:` and `hostPort:`. A source guard rejects numeric host-port
policy in Dhall, Haskell, generated Kind/nvkind YAML, and chart/test client fixtures. The sprint closes when the
`ClusterConfigSpec` path-label and intent-target cases exist and the demo host-static gate passes. The module/400-line
budgets are checked before implementation; any type, adoption, fourth module, or overflow is split.

On 2026-08-23 `ClusterConfigSpec` covered both golden renderings and the complete demo gate passed 142/142
under `--ghc-options=-Werror`.

On 2026-12-03 `requireCanonicalPath` takes the role label (`cluster durable target` or `Docker-host data path`) and names the
label and the quoted path in every refusal, and the `ClusterConfigSpec` case "digest, slice, and paths fail closed" asserts
the exact `Left` text for a relative path, `/srv/demo/../.data`, `/srv/./demo` and `/srv//demo`; it passed.

Dated evidence, 2026-12-07: `renderExactClusterConfig` and `verifyExactClusterConfig` now take the plan-owned cluster
name as an argument, and `withExactPlanOwnedClusterConfig` supplies `planOwnedClusterName base`; the renderer no longer
resolves a plan from the config's own project and profile, which named the Production cluster for a Harness base. The
exported `exactClusterNodeMappings` is the one function that yields both the wrapper's node mappings and the
control-plane relay target of every exposure intent. `ClusterConfigSpec` passed all 6 cases, including "a projected
durable target that is not canonical is refused with its role label" (a relative, `/srv/../demo`, `/srv/./demo` and
`/srv//demo` source root each refused with the `cluster durable target` label and the quoted path, and `/srv/demo`
accepted) and "every exposure intent relays to the control-plane node of the plan-owned cluster it is rendered for"
(for a Production and a Harness cluster name, with the two names asserted different, under both drivers, every intent
targets `<cluster>-control-plane` and the mappings equal the closed driver's exact node list). A demo test cannot
construct a `PlanOwnedCluster` base, because that needs a project plan, its budget partition, and an execution that
only the core fixtures can admit, so the intent-to-mapping join is asserted at `exactClusterNodeMappings` and not
through a bound wrapper; the wrapper-level assertion is Sprint 24.20a's. The complete demo suite passed all 277
cases under `-Werror` on `linux-cpu`.

#### Remaining Work

None.

### Sprint 24.20: Plan-owned cluster driver/config package [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Lifecycle.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`demo/src/HostBootstrapDemo/ClusterConfig.hs`, `core/hostbootstrap-core/test/ClusterReconcileSpec.hs`,
`demo/test/ClusterConfigSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Cluster.Lifecycle`, `HostBootstrap.Cluster.Reconcile`,
`HostBootstrapDemo.ClusterConfig` (3; cap 3)
**Sprint budget**: one new named type, `PlanOwnedClusterConfig`, and no call-site adoption; at most 400
production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/generic_project_model.md`

#### Objective

Bind the exact closed driver, canonical rendered config, exposure intents, and plan-owned cluster package into the one
input accepted by cluster preparation.

#### Deliverables

- Opaque `PlanOwnedClusterConfig` is the sole named type and binds the exact existing `PlanOwnedCluster`, closed
  Kind/nvkind driver, canonical bytes/digest, config/state paths, semantic exposure intents, node mappings, and workload slice.
- `withPlanOwnedCluster` first constructs the existing base `PlanOwnedCluster` from the planned provider
  resource and admitted provider→cluster edge (`withExecutionOwnedCluster` on the action side), without runtime
  dependency or config recursion; the base join refuses a provider that is not an exact dependency of the
  cluster node and a budget slice of another cluster resource. The binder `withPlanOwnedClusterConfig`, exported
  from `HostBootstrap.Cluster.Lifecycle`, then produces the wrapper. Core cannot render a project's config, so
  the binder checks structure rather than canonical-render equality: non-empty bytes of at most 1 MiB whose
  SHA-256 equals the supplied digest, state and config paths equal to the driver-derived paths under the
  plan-owned durable root, no `hostPort:` or `extraPortMappings:`, a non-empty duplicate-free intent set, node
  mappings equal to the closed driver's node suffixes, and a non-empty duplicate-free workload slice. The demo's
  only producer, `withExactPlanOwnedClusterConfig`, renders through Sprint 24.19's `renderExactClusterConfig`
  under the same driver it binds, so the canonical-render and driver/config match is the consumer wrapper's.
  Runtime dependency is consumed only when preparing the reconcile.
- Cluster preparation hardcodes no `Kind` driver and resolves no driver independently; it consumes the completed
  wrapper and exposes no raw path, driver text, or alternate config argument.
- `PreparedClusterReconcile` retains that exact package so every reconcile, cordon, readiness, and cleanup
  operation observes one driver, bytes digest, path set, mapping set, and ownership identity.
- Each binder or base-join refusal above returns `ClusterPackageMismatch` before backend discovery or mutation.

#### Validation

`ClusterReconcileSpec` covers exact retention of driver, bytes, intents, mappings, and workload slice, the
plan-derived config digest, and a Harness plan's isolated config; `ClusterConfigSpec` covers the demo render;
compile-fail fixtures cover sole construction. The source-text case "the config binder is closed over both
drivers and every independent mismatch" pins message presence only and is not refusal coverage. The sprint
closes when the behavioural binder cases and Sprint 24.20a's demo wrapper case exist and the core and demo
host-static gates pass. The sole-type/module/line budgets are checked before implementation; overflow is split.

On 2026-08-23 the complete core gate passed 2,428/2,428 and the demo gate passed 142/142 under
`--ghc-options=-Werror`.

On 2026-12-07 the binder cases were found already present: `configBinderCases` in
`core/hostbootstrap-core/test/ClusterReconcileSpec.hs` changes one input of `withPlanOwnedClusterConfig` on the fixture's
base package at a time under both drivers and asserts the exact `ClusterPackageMismatch` message for a wrong digest, state
path, config path, `hostPort:` bytes, `extraPortMappings:` bytes, an empty intent set, duplicate intents, the other
driver's node mappings, and an empty or duplicated workload slice, and "config binder admits exact values for both
drivers" is the positive case. `ClusterReconcileSpec` passed all 34 cases under `-Werror` on `linux-cpu`.

The demo wrapper case is Sprint 24.20a's, whose dated run also covers this sprint's core and demo suites.

#### Remaining Work

None.

### Sprint 24.20a: Bound demo cluster config over a real plan [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Config.hs`, `demo/test/ClusterConfigSpec.hs`
**Production modules**: `HostBootstrapDemo.Config` (1; cap 3)
**Sprint budget**: one instance and its spec case; no new named type and no call-site adoption.
**Substrates**: linux-cpu
**Contracts checked**: none; no public surface or doctrine changes.

#### Objective

Prove at the consumer boundary that the demo's only producer of `PlanOwnedClusterConfig` binds the exact canonical
render, over a base package built from the demo's own chain through public functions.

#### Deliverables

- `ProjectConfig` has a `BudgetCfg` instance reading the same envelope its `cfgResourceEnvelope` projects into every
  step execution, so a consumer holding a plan can derive the cluster's budget slice.
- The case admits the demo chain as a Production plan through `withProductionRoot`,
  `withProductionLifecycleProfile` and `withProjectPlan`, projects the cluster and provider resources, budgets the
  cluster slice, joins them with `withPlanOwnedCluster`, and calls `withExactPlanOwnedClusterConfig`. Core exports
  nothing new.
- On a Windows gate host the same case accepts only the plan or render refusal of a non-POSIX project root.

#### Validation

`demo/test/ClusterConfigSpec.hs`, "the demo wrapper binds the exact canonical render and node mappings to a plan-owned
Kind and nvkind cluster": the bound bytes equal `renderExactClusterConfig`'s under the same driver and cluster name,
Kind maps `control-plane` alone, and nvkind maps `control-plane` and `worker`, each under the plan-owned cluster name.

On 2026-12-10, on the x86_64 Ubuntu 24.04 desktop with GHC 9.12.4, `cabal build all` and `cabal test all` from `demo/`
passed: that project's `all` runs the core suite (6,071 of 6,071), the `provider-live` component with its live provider
run not requested, and the demo suite (346 of 346). `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` passed from the repository root, as did the focused `DocValidatorSpec`
from `core/`. The `core/` project's own `cabal test all` was not run, and the Windows branch of the case has not run.

#### Remaining Work

None.

### Sprint 24.21: Closed Kind/nvkind cluster and exposure backend [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/internal/cluster-backend/HostBootstrap/Cluster/Backend/Internal.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Cluster.Backend.Internal` (2; cap 3)
**Sprint budget**: no new named contract and no project call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`,
`documents/operations/demo_runbook.md`

#### Objective

Resolve the plan-owned Kind or nvkind driver into one closed backend that retains every exact host tool and
config term needed for reconcile, runtime-owned relay exposure, cordon, readiness, and cleanup.

#### Deliverables

- Backend discovery consumes only `PlanOwnedClusterConfig` and resolves exactly the closed Kind or nvkind
  branch; caller-selected driver names, executables, paths, and argument lists are absent.
- `discoverStrongClusterBackend` probes nothing. Tools are resolved once into the typed `HostConfig` (§ K), and
  discovery admits the backend only when the branch's creation driver and Docker, Kubectl, and Helm all resolve
  there; a missing tool is `Unsupported` and mints no capability. The hidden `StrongClusterBackend` retains that
  `HostConfig`, the closed driver, the canonical config bytes and digest, the ownership identity, the
  plan-owned kubeconfig path, and a readiness-version counter. It retains no per-tool executable identity and no
  store: the writable state directory and the Phase 16 clause-holding protected store are established when each
  transaction enters it. Flock, Python, and supervisor identities are absent; Phase 16 owns no such locking
  front end or interpreter and this sprint does not create one.
- Every subprocess invocation is generated internally from the retained branch and exact package; nvkind never
  falls back to Kind and a Kind backend refuses an nvkind package before any command.
- Existing reconcile, applied-cordon, readiness, and cleanup calls accept only the resolved closed backend and
  retain their lock, fresh-observation, generation, and exact-identity guarantees.
- After cluster readiness, the backend realizes Sprint 24.19's service intents through the generic
  cluster-lifecycle exposure operation. The exact derived project image supplies the hidden relay process;
  Docker joins it to the cluster network and atomically publishes each relay listener on loopback with no
  host-side number. Exact inspection returns one resolved mapping per declared service and no others.

#### Validation

`ClusterBackendSpec` and compile-fail fixtures cover both branches, `HostConfig` tool admission ("a configuration
missing one cluster tool mints no capability", "a configuration carrying all three is admitted with no probe"),
exact invocations, replacement/mismatch refusal, no fallback, and all lifecycle operations. The core host-static gate must pass.
The module and 400-line budgets are checked before implementation; any new type or adoption is split.

#### Remaining Work

None. Completed 2026-08-23. The closed backend creates one identity-labelled immutable-image relay on the Kind
network, lets Docker select loopback ports, exact-inspects every declared mapping, and conditionally releases
only the recorded identity. Focused exposure tests passed 11/11, all 519 compile-fail boundaries passed, and
the complete core gate passed 2,428/2,428 under `--ghc-options=-Werror`.

### Sprint 24.22: Cluster-domain readiness and exposure recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`,
`core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Cluster.Reconcile`,
`HostBootstrap.Lifecycle.Dependency.Internal` (3; cap 3). The 2026-12-07 closure also edited the three call
sites of the changed renderer (`HostBootstrap.Substrate.Provider.Backend`, `HostBootstrap.Handoff`,
`HostBootstrap.Handoff.Receiver`), so five modules changed and the three-module cap was exceeded by call-site
adaptation only
**Sprint budget**: no new named contract and no project call-site adoption; at most 400 production Haskell
lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Produce and later open a cluster-domain runtime package so successors receive freshly reprobed lexical
`ClusterReadiness` and exact resolved exposures, never carried witnesses or reconstructed ports.

#### Deliverables

- Only exact action-local reconcile settlement followed by applied cordon and ready settlement may register a
  pending cluster-domain package; its commitments bind the plan-owned cluster config, driver/backend origin,
  generation, expected ownership/cordon/ready outcomes, route, and expiry without claiming a committed row.
  `registerClusterRuntimeDependencyPackage` refuses a producer gate for another plan before it runs any
  exposure call, so a refused registration starts no relay and writes no exposure record.
- The cluster service's probe and exposure response renderers apply the bounds their verifiers enforce, so the
  service never sends wire that every client rejects.
- `Cluster.Backend` registers the bounded fresh-readiness closure in an invocation-owned opaque live-service
  registry separate from the canonical package registry. The closure captures the strong backend/readiness
  source; no `ClusterReadiness` witness is stored in either registry.
- The hidden cluster-domain opener (`withFreshClusterRuntimeDependency`) is available only to the fixed successor
  node after `Chain` acknowledges the producer gate. Through `withClusterRuntimeDependencySuccessor` it checks the
  successor-visible coordinates: cluster domain, plan digest, scope, resource key, frame, the carried handle's
  generation, route, and expiry. The backend origin is read from the package itself, and the journal and ready
  commitments are not compared by the opener; all three stay bound by the package commitment that selects the
  separate live service. It then executes a fresh backend readiness observation and passes the verified probe
  response to the recovered-readiness producer `withRecoveredClusterReadiness`, which Sprint 16.10 places in the
  hidden `HostBootstrap.Cluster.Observation.Internal` and makes re-probe on every reprobe. That producer
  reconstructs `ClusterReadiness` only inside a lexical continuation; the opener introduces no separate
  reconcile/cordon/ready durable rows or journal-promotion API.
- Canonical package presence or action-local ready settlement alone is insufficient. A wrong domain or
  coordinate, a changed carried cluster generation, an absent or duplicate package, replay, stale probe, or
  failed readiness yields no witness. A config or driver mismatch is detected only through the package
  commitment and the live service it selects, not by a separate opener comparison.
- The package, wire, and canonical registry cannot contain or expose `ClusterReadiness`, an applied-cordon capability, managed
  backend handle, raw probe, journal writer, reusable receipt, or a value escaping the lexical continuation.
- The package commits each semantic service to its resolved-exposure identity. Its opener re-inspects the exact
  relay and mappings before exposing endpoints lexically; a port number without matching relay/cluster
  generation and ownership operation carries no authority.

#### Validation

`ClusterBackendSpec`, `LifecycleDependencySpec`, and compile-fail fixtures cover exact production, fresh open,
every mismatch/staleness case, non-escape, and absence of forbidden witnesses. The core host-static gate must
pass. The module and 400-line budgets are checked first; any new type or adoption is split. Closure requires
the gate-ordering, successor-exposure, exposure-request, and render-bound cases named under Remaining Work to
exist and pass under `cabal test all` from `core/`, followed by the core host-static gate.

Dated evidence, 2026-08-23: the cluster package commits its exact resolved service set and the live opener
freshly re-inspects it before yielding readiness and opaque exposures lexically; nonce replay, changed mapping,
wildcard, malformed response, and cross-service attempts refuse through the direct backend exposure calls in
`ClusterBackendSpec`. All 519 compile-fail boundaries and the complete 2,428-case core gate passed under
`--ghc-options=-Werror`.

Dated evidence, 2026-12-07: `registerClusterRuntimeDependencyPackage` now evaluates the producer-gate plan check and the
package's own constructor validation before its first `runClusterExposureCall`, through a pure `refusal` guard, and
only then enters `registerValidatedClusterRuntimeDependencyPackage`, so a refused registration starts no relay.
`renderRuntimeDependencyProbeResponse` returns `Either Text ByteString` and refuses a non-canonical nonce and generation
0 (`runtime dependency probe generation is not positive`); `renderRuntimeDependencyExposureResponse` refuses a final wire
over `maximumProbeBytes` (`runtime dependency exposure response exceeds its canonical bound`); the cluster runtime
service, the provider and provider-share services in `core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`, and the two `HostBootstrap.Handoff`
and `HostBootstrap.Handoff.Receiver` response paths return those refusals as `Left`. New and strengthened cases, all passing
under `-Werror` on `linux-cpu`: "a foreign producer gate is refused before any relay is created" in `ClusterWorkloadSpec`
(the fixture `withForeignGateChartFixture` in `ClusterReconcileSpec` registers with a gate recorded for another plan; it
asserts the `the producer gate names another plan` refusal, an empty `FakeCluster.readRelays root`, and no `relay-create`
among the recorded cluster mutations); "successor recovery returns freshly inspected exact exposures" now asserts host
port 41000, the relay identity and mapping read back with `FakeCluster.readRelays`; "successor readiness refuses a
replacement relay identity" and "successor readiness refuses a changed relay mapping" first admit a fresh successor on the
untouched relay, then rewrite it with `FakeCluster.writeRelays` and assert the refusal and that the continuation did not
run; "exposure requests refuse another domain and another package commitment" asserts both exact refusals; "probe and
exposure response renderers refuse what their verifiers refuse" covers generation 0, an empty and an oversized nonce,
an exposure set within the bound, and one over 128 KiB. The foreign-gate case lives in `ClusterWorkloadSpec` rather than
`ClusterBackendSpec` because the chart-workload fixture that holds the prepared cluster gate is in `ClusterReconcileSpec`.
The no-exposure-record assertion is structural: the case checks the relay table and the mutation list, not the protected
store, because the call that writes the record is never reached. Results: `LifecycleDependencySpec` and `ClusterWorkloadSpec`
15 of 15 before the port-mapping correction and the changed case re-run alone, `ClusterBackendSpec` 113 of 113,
`ClusterReconcileSpec`, SealedExport, `LifecycleDependencySpec`, and `ClusterWorkloadSpec` together 49 of 49,
`HandoffSpec` and `ChainSpec` 329 of 329.

#### Remaining Work

None.

### Sprint 24.23: Exact cluster reconcile, exposure, cordon, and readiness adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one cluster lifecycle call-site adoption and no new named contract; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Adopt one exact demo cluster call site from fresh provider recovery through reconcile, readiness, runtime-owned
exposure, applied cordon, and cluster-package production.

#### Deliverables

- The action-side plan projection attaches the already-validated exact Sprint 24.7 budget to the executing
  cluster resource under fresh partition indices and joins the cluster/provider resources using only the
  opaque `StepExecution`'s retained plan metadata; it never reconstructs a sibling `ProjectPlan`. The call
  site consumes that slice, Sprint 24.20 plan-owned cluster config, Sprint 24.21
  backend, and a provider package from the interpretation registry; it accepts no independent driver/config,
  provider handle, readiness flag, or cluster name.
- It is the sole child-side opener of the admitted provider package: before reindexing it authenticates the
  exact parent→child `PlanDigestBinding` and selected immediate topology edge; after fixed-node acknowledged
  sequencing it requests a parent-serviced fresh probe, refines a lexical `RunningProviderDependency`, then
  prepares and runs
  the exact cluster reconcile, journals
  ownership, settles the observed cluster, applies the exact cordon, and only then settles fresh readiness.
- Within that lexical readiness continuation it invokes Sprint 24.22's producer, registers the invocation-owned
  live readiness service separately, and stores only a pending cluster-domain package in the canonical
  registry. Only the fixed chart successor reached after `Chain` acknowledges the producer gate may open it;
  failure, retry, or a fresh invocation destroys both registries.
- Failure or replacement at any stage produces no readiness/package and unwinds only journal-proven owned work;
  wrong provider/cluster/frame/config/driver/budget/generation or out-of-order cordon is refused before use.
- Exposure settlement occurs only after exact cluster readiness and before cluster-package publication. The
  action supplies semantic targets, never candidate host ports; reverse removes the identity-bound relay before
  cluster deletion.
- Direct and VM/container lanes reach this same call-site shape through their distinct admitted provider routes;
  no compatibility export or hardcoded Kind is permitted. The Direct nvkind lane carries two demo-local steps
  that run typed `HostConfig` tools outside the core backend. Before rendering, `discoverDirectDockerHostDataPath`
  lists and inspects Docker containers to find the durable bind source. After ready settlement and before
  exposure, `ensureDirectNvidiaClusterRuntime` probes the Docker NVIDIA runtime and the `nvidia` RuntimeClass,
  installs the `nvdp` device-plugin Helm release, and polls allocatable GPUs. That release lives inside the owned
  cluster, has no journal row of its own, and is removed with the cluster by cluster deletion.

#### Validation

`CommandsSpec` plus the core cluster specs cover both lanes, action-side exact-plan/slice projection, exact
order (including `ensureDirectNvidiaClusterRuntime` between readiness and exposure on the Direct lane), package
carriage, failure unwind, and every mismatch. The core and demo host-static gates must pass. The one-adoption/module/line budgets are checked before
implementation; overflow is split before the call site lands.

#### Remaining Work

None. Completed 2026-08-23. The single VM/Direct adopter orders provider recovery, plan/config/backend binding,
reconcile, cordon, readiness, exposure settlement, and package publication. Both reverse routes recover and
remove the identity-bound relay before cluster deletion. `CommandsSpec` passed 58/58; the complete core and
demo gates passed 2,428/2,428 and 142/142 under `--ghc-options=-Werror`.

### Sprint 24.24: Planned chart/workload resource [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`,
`HostBootstrap.ProjectPlan` (3; cap 3)
**Sprint budget**: one new named type, `ChartWorkloadResource`, and no call-site adoption; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Represent the demo chart deployment as one exact plan-owned workload resource rather than a raw Helm mutation.

#### Deliverables

- Opaque `ChartWorkloadResource` is the sole named type and is projected only from a finalized chart/workload
  step at its exact cluster frame and operation key; callers cannot construct its resource key or frame.
- Its stable plan bytes bind chart artifact digest, release, namespace, canonical values digest, image identity,
  canonical workload/partition declaration key and digest, service role, cluster resource, and exact effects;
  they do not contain the later generative `PlannedWorkloadSet` or `BudgetPartition` values.
- Plan admission requires exactly one matching cluster parent and declared workload/partition identity, and
  refuses missing, duplicate, sibling, ancestor, wrong-frame, wrong-scope, or cross-plan resources before
  execution. Sprint 24.25 later matches the generative Sprint 24.7 outputs to those retained declarations.
- The resource's operation participates in the existing lifecycle session so `Chain` supplies its own exact
  `PreparedGate`; no demo code mints, stores, or accepts a gate independently.
- Reverse identity is derived from the same planned release/namespace/resource fields and cannot select another
  release, delete a shared namespace, or infer ownership from a live Helm listing.

#### Validation

`ProjectPlanSpec` and compile-fail fixtures cover stable bytes, exact parent/partition admission, gate ownership,
reverse identity, hidden construction, and every mismatch, including the zero-declaration chart step in Remaining
Work. The sprint closes when that case, the cross-frame and duplicate cluster-parent cases, the execution-terms
case, and the `CoerceChartWorkloadResourceRoles` fixture exist and pass and the core host-static gate passes. The sole-type/module/line
budgets are checked before implementation; overflow is split.

`ChartWorkloadResource` is abstract and generative, and its only projection reads an admitted
`core:deploy-chart` declaration. Admission refuses a declaration on a non-chart step, more than one declaration
on a step, an empty declaration field, and a chart declaration without exactly one prior same-frame
`core:deploy-kind` dependency. Stable plan format 5 binds the declaration and its cluster dependency; every
structural/recovery decoder consumes the same schema. The public reverse identity is derived from the admitted
release, namespace, and workload declaration key. Focused validation passed 92 indexed-plan tests and the
hidden-construction compile-fail fixture. On 2026-08-22 the complete core gate passed 2,413/2,413 in 163.08
seconds under `--ghc-options=-Werror`. The sprint introduced its one declared named type, used all three allowed
production modules, adopted no call site, and stayed below 400 added production Haskell lines.

On 2026-12-08 the Remaining Work closed. `validateChartWorkloadDeclarations` now refuses a `core:deploy-chart` step
with no declaration through `chart workload declaration count` (`one`, observed `0`), and
`projectPlanExecutionTermsKernel` maps only `PlanResourceKindMismatch` to `Nothing`; any other projection failure
stops with its own binding mismatch rather than reporting a missing operation. `ProjectPlanSpec` gained the
undeclared-chart admission refusal, the cross-frame cluster refusal (`none`), and the execution-terms case (a cluster
node carries no declaration, the chart node carries exactly its declaration). `CoerceChartWorkloadResourceRoles.hs` is
registered in `CompileFailSpec` with one `coerce` per index. The duplicate same-frame cluster refusal cannot be reached
through admission, because `mkStepPlan` already refuses two `core:deploy-kind` steps with `DuplicateStepIdentities`;
the case "a second same-frame cluster dependency cannot reach chart admission because the step plan refuses duplicate
cluster steps" pins that earlier refusal and the `duplicate` branch stays as defence in depth. Fixtures that relied on
the gap (`TeardownSpec` plans, the `RecursiveLifecycleSpec` managed fixture, and the root-resource-coordinates case in
`ProjectPlanSpec`) now declare their chart and carry a same-frame cluster step. Focused runs passed: `indexed
project-plan foundation` 156/156, `CoerceChartWorkloadResourceRoles`, `ReconcileSpec` 159, `ClusterReconcileSpec` 34,
`ClusterWorkloadSpec` 15, `ClusterBackendSpec` 113, `TeardownSpec` 112, `RecursiveLifecycleSpec` 43, `CLISpec` 144,
`BudgetSpec` 64, `ChainSpec` 67, and the demo suite 277/277.

#### Remaining Work

None.

### Sprint 24.25a: Exact workload/partition declaration binding [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload/Binding.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/BudgetSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Plan`, `HostBootstrap.Cluster.Budget`,
`HostBootstrap.Cluster.Workload.Binding` (3; cap 3)
**Sprint budget**: no new named contract and no call-site adoption; at most 400 production Haskell lines. Split
before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Give Sprint 24.25 a caller-free, canonical equality between the stable chart declaration and the generative
workload-set/partition outputs.

#### Deliverables

- The hidden plan kernel folds the exact chart declaration, stable plan digest, and same-frame cluster key only
  while the nominal `ChartWorkloadResource` is in scope; no facade exposes a constructor or caller-authored
  replacement record.
- `PlannedWorkloadSet` and `BudgetPartition` retain deterministic canonical identities derived from their exact
  ordered workloads, budgets, and slices. Empty text, delimiter ambiguity, reordering, resource substitution,
  or budget drift changes or refuses the identity.
- One equality fold joins the chart declaration key/digest to the exact generative workload set and partition;
  callers supply neither an expected key nor an expected digest, and a mismatch yields no continuation.
- Existing budget admission semantics and nominal indices remain unchanged, and no backend command is run.

#### Validation

`ProjectPlanSpec` and `BudgetSpec` cover deterministic identity, ordering and budget sensitivity, exact match,
all declaration substitutions, and absence of a caller-authored digest seam. The complete core host-static gate
must pass. The no-type/module/line budgets are checked before implementation. Closure requires the
delimiter-ambiguity case named under Remaining Work to exist and pass under `cabal test all` from `core/`.

Dated evidence: the chart resource retains its stable plan digest and same-frame cluster key behind a hidden
detail fold. `PlannedWorkloadSet` and `BudgetPartition` derive length-framed SHA-256 identities from exact ordered workload,
overhead, resource/frame, slice, and quantity fields; the workload key is hash-framed as well. The pure binding
fold compares all three identities and releases no continuation on substitution. Focused `BudgetSpec` passed
25/25 cases, including ordering, quantity, budget, and declaration drift. On 2026-08-22 the complete core gate
passed 2,416/2,416 in 165.67 seconds under `--ghc-options=-Werror`. The sprint added no named type or call-site
adoption, used all three allowed production modules, and stayed below 400 added production Haskell lines.

Dated evidence, 2026-12-03: the `BudgetSpec` case "workload identity retains exact authoring order without delimiter
ambiguity" now also compares the boundary-shift pair (replicas `1` with CPU `11` against replicas `11` with CPU `1`) and asserts
different `plannedWorkloadSetDigest` values; it passed.

#### Remaining Work

None.

### Sprint 24.25b: Chart dependency and journal preparation kernel [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/test/ClusterReconcileSpec.hs`, `core/hostbootstrap-core/test/ReconcileSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Reconcile`, `HostBootstrap.Reconcile` (2; cap 3)
**Sprint budget**: no new named contract and no call-site adoption; at most 400 production Haskell lines. Split
before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/hostbootstrap_core_library.md`

#### Objective

Seal the chart operation's exact ready-cluster dependency and durable prepare gate through the existing generic
reconciliation journal without exposing resource-handle construction.

#### Deliverables

- `ClusterReadiness` projects its retained managed cluster handle only through the public read-only cluster
  module; callers cannot construct or relabel readiness evidence.
- One chart-specialized generic reconciliation kernel derives the chart handle, operation descriptor, exact
  cluster dependency, call digest, observation version, and operation/precondition pair from the nominal chart
  resource, ready cluster handle/probe, and `PreparedGate`. The chart handle's generation does not move with the
  gate's fence epoch, so an unchanged committed chart settles unchanged after a fence rotation.
- The kernel rejects wrong cluster identity, empty call digest, stale/foreign gate, missing or duplicate
  dependency, failed readiness reprobe, and zero fence/version before yielding its generative continuation.
- No workload backend command, activation witness, or new result/type is introduced.

#### Validation

`ClusterReconcileSpec` and `ReconcileSpec` cover the exact ready dependency and every substitution/refusal.
The complete core host-static gate must pass. The no-type/module/line budgets are checked before implementation.
Closure requires the readiness-refusal case named under Remaining Work to match its exact refusal, and the
fence-rotation unchanged-settlement case to exist, both passing under `cabal test all` from `core/`.

Dated evidence, 2026-08-22: `ClusterReadiness` exposes only its read-only handle/probe projections, and the
generic chart preparation kernel derives and seals the exact cluster dependency, chart handle, operation
descriptor, call digest, gate, operation, and preconditions. Focused `ClusterReconcileSpec` and `ReconcileSpec`
coverage passed, including wrong-cluster, failed-readiness, and wrong-gate refusals; the complete core gate passed
2,421/2,421 after the forward workload slice was added. The guarantee that callers cannot construct readiness
evidence also depends on the recovered-readiness constructor `withRecoveredClusterReadiness` leaving the public
surface; Sprint 16.10 owns that change, and Sprint 24.25d closes on it.

On 2026-12-08 the Remaining Work closed. The `ReconcileSpec` chart fixture now calls `assertFailure` with the failing
layer for every projection, cluster-observation, operation, and settlement failure instead of returning a
`Failure`, and "chart preparation refuses a failed readiness reprobe" asserts the exact
`Failure (FailureDetail "readiness" "not ready" ReprobeBeforeRetry)` the preparer returns. The chart handle's
generation no longer follows `preparedGateFence`: `withPreparedChartWorkloadOperation` and
`withPreparedStepChartWorkloadOperation` take the prior `PriorCommitProof` of the chart and observe that record's
generation, or the first generation when none exists. `verifyChartPersistedJournalRecord` binds a persisted journal
record to the chart's plan digest, key, and frame, since a chart is not a `PlannedResource`. The cases "an unchanged
committed chart settles unchanged after the lease fence rotates" settles a chart under a fence-1 gate and prepares it
again with the prior proof under a fence-2 gate, and asserts both observations carry generation 1 and the second
settlement is `Unchanged`. `Cluster.Workload` passes no prior proof, so every chart it prepares observes the first
generation. `ReconcileSpec` passed 160 of 160 and `ClusterWorkloadSpec` 15 of 15.

#### Remaining Work

None.

### Sprint 24.25: Prepared and settled chart/workload backend [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Cluster.Workload`, `HostBootstrap.Cluster.Backend` (2; cap 3; Cabal
metadata is not a production module)
**Sprint budget**: one new named type, `PreparedChartWorkload`, and no call-site adoption; at most 400 production
Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/hostbootstrap_core_library.md`

#### Objective

Prepare, run, observe, journal, and settle the exact chart resource behind readiness evidence,
without adding a parallel result type.

#### Deliverables

- Cabal-hidden `PreparedChartWorkload` is the sole named type and retains the exact planned resource,
  `PreparedGate`, freshly opened lexical `ClusterReadiness`, successor execution descriptor,
  canonical values/image digests, and operation attempt/version.
- Its only preparer checks that readiness, resource, cluster identity, plan, scope, frame, gate, canonical values,
  and declared effects all match the stable plan before Helm or Kubernetes access. Runtime role activation is
  installed for the deployed service revision; it is not controller authority and is never made available to
  the deployment action.
- `Cluster.Backend` renders the one producer-owned Helm/Kubectl transaction internally from the registered
  cluster runtime service and exact package fields; callers provide no executable, raw arguments,
  release/namespace, values path, or readiness flag.
- The prepared value runs and settles inside its hidden eliminator, returning the existing generic
  `ReconcileResult`/`ChangeView`; replacement, stale readiness/activation/gate, digest drift, foreign release,
  partial apply, timeout, or unready workload refuses, and no second named result is introduced. A foreign
  release is an existing Helm release of the planned name and namespace that does not carry this chart
  resource's ownership identity; the backend refuses it before `helm upgrade --install` and never adopts it.
- Plan admission gives every chart declaration an activation frame, so the one public preparer is
  `withPreparedActivatedChartWorkload`, which requires a canonical activation revision. No public preparer
  deploys a chart without its root-signed revision.
- Reverse cleanup is the independently bounded no-new-type Sprint 24.25c immediately below.

#### Validation

`ClusterWorkloadSpec` and compile-fail fixtures cover sole forward preparation, exact apply rendering,
Changed settlement, journal/version binding, canonical-value drift, malformed success, readiness failure, and
no second result type. The sprint closes when the foreign-release, activation-revision, other-cluster, and exact
negative-refusal cases in Remaining Work exist and pass and the core host-static gate passes. The sole-type/module/line budgets are checked before implementation; reverse cleanup is
split because the combined implementation exceeds 400 lines.

On 2026-08-22 nine focused `ClusterWorkloadSpec` cases covered exact apply, drift and malformed-output refusals,
rollout failure, conservative no-op settlement, cleanup convergence, replay, and route substitution, and the
complete core gate passed 2,429/2,429 with `--ghc-options=-Werror`. Cabal-hidden `PreparedChartWorkload` is
produced only after exact declaration, freshly recovered cluster-readiness, values-digest, dependency, and
journal-gate checks; the producer-owned runtime service renders Helm upgrade/install through stdin followed by
the exact Kubectl deployment rollout.

On 2026-12-08 the Remaining Work closed. `serveClusterChartRequest` now runs a read-only `helm get metadata` for
the planned release in the planned namespace before any upgrade and installs with
`--labels hostbootstrap.io/chart-owner=<identity>`, the identity being a digest of the planned release, namespace, and
deployment. A release that exists with no such label, or with another value, is refused with
`foreign Helm release <release> exists without this chart resource's ownership label`, which the successor settles as
`BackendFailed` with `DoNotRetry`; no `upgrade` is issued. `ClusterWorkloadSpec` covers a fake release with no label and
one with another identity (each refused, with no `upgrade` in the fake's recorded Helm commands) and the same release
installed and then reprepared under its own label (two upgrades, `Changed Created` then the conservative
`Changed Repaired`). withPreparedChartWorkload is deleted from `Cluster.Workload` and `Cluster.Backend`;
`withPreparedChartWorkloadInternal` and the retained package field take the revision as `Text`, and every
`ClusterWorkloadSpec` caller uses `withPreparedActivatedChartWorkload` with a 64-hex revision. The refusals for `../x`,
a 64-character uppercase value, and a 63-character lowercase value each return the exact
`FailureDetail "prepare chart workload" "activation revision is not a canonical SHA-256 basename" DoNotRetry` with no
Helm command recorded, and a cluster resource other than the declaration's returns
`chart declaration names another cluster resource`. The values, malformed-install, rollout, and cleanup-output negatives
now assert their exact `failedOperation`, `failureCause`, and disposition, and the values case asserts that no
`helm-release-<release>` marker exists afterwards. `ClusterWorkloadSpec` passed 23 of 23 after the change.

#### Remaining Work

None.

### Sprint 24.25c: Journal-owned chart/workload reverse cleanup [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Workload`, `HostBootstrap.Cluster.Backend` (2; cap 3)
**Sprint budget**: no new named type and no call-site adoption; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/hostbootstrap_core_library.md`

#### Objective

Release the exact Helm workload owned by a settled forward chart resource without replaying forward preparation
or exposing command construction.

#### Deliverables

- One hidden eliminator consumes only the exact managed forward settlement and the planned release, namespace,
  and resource identity retained by the prepared package; it admits no caller-supplied executable or arguments.
- The backend renders Helm uninstall and authoritative absence observation internally under the retained backend.
- Removed and already-absent releases converge through existing reconciliation views. A foreign settlement
  (`withSettledChartWorkloadCleanup`), an unrecognized successful uninstall, a failed uninstall, a `helm status`
  that still reports the release after uninstall, and any other `helm status` failure refuse.
- Cleanup requires no `PreparedGate`, `ClusterReadiness`, activation witness, values bytes, or second result type.

#### Validation

`ClusterWorkloadSpec` covers exact uninstall rendering and absence convergence ("cleanup removes the exact
settled release and converges over absence") and malformed-success refusal ("cleanup refuses an unrecognized
successful uninstall"). The sprint closes when the refusal, release-marker, and verified-bundle cases in
Remaining Work exist and pass and the complete core host-static gate passes; the no-type/module/line budgets are checked before implementation.

On 2026-08-22 the complete core host-static gate passed 2,423/2,423 with `--ghc-options=-Werror`. The
no-new-type cleanup fold admits only a generic managed forward settlement for the exact nominal chart resource,
derives release and namespace from the stable declaration, and renders Helm uninstall and status internally. The
cleanup addition uses the same two production modules, adds no named type, and remains below 400 production
Haskell lines.

On 2026-12-03 `FakeCluster` gained `armHelmUninstallFails`, `armHelmStatusStuck` and `armHelmStatusError`, and
`ClusterWorkloadSpec` asserts the `cleanup chart workload` refusal for a failed uninstall, a release the status still
reports after uninstall, and a status that fails with stderr other than `not found`. The cleanup case now asserts the
fake's `helm-release-<release>` marker exists before cleanup and is gone after it. The `ClusterWorkloadSpec` and
`ClusterBackendSpec` groups passed (120 of 120).

On 2026-12-08 the verification cases closed. "a foreign chart release cannot be cleaned up" settles the chart as a
`BackendForeign` observation through `withPreparedChartWorkloadOperation` and `completeReconcile`, then expects
`runChartWorkloadCleanupCall` to return `FailureDetail "prepare chart workload cleanup" "a foreign chart release cannot
be cleaned up" DoNotRetry` with no Helm command recorded. "the verified-bundle teardown uninstalls the planned release
once and converges over absence" installs the fixture chart, renders and verifies a managed
`VerifiedResourceRecordBundle` for it, and runs `runVerifiedChartWorkloadCleanupCall` twice: the fake Helm records exactly
one uninstall of the planned release in the planned namespace and the second run converges over `not found`. "a
non-managed verified bundle cleans up nothing and runs no Helm command" runs the same call on a released bundle and
observes `Right ()` for both runs with no Helm command recorded. `ClusterWorkloadSpec` passed 23 of 23.

#### Remaining Work

None.

### Sprint 24.25d: Successor-local chart and readiness recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Lifecycle.Plan`, `HostBootstrap.Lifecycle.Execution.Internal`,
`HostBootstrap.Lifecycle.Dependency.Internal`, `HostBootstrap.Reconcile`, `HostBootstrap.Cluster.Reconcile`,
`HostBootstrap.Cluster.Workload`, `HostBootstrap.Cluster.Backend` (7; above the § G cap of 3). This is a
recorded § G exception: the one successor-recovery path threads a single descriptor field, carrier rebind,
package opener, and readiness reconstruction through each owner's fixed entry, and no module gained a second
contract.
**Sprint budget**: no new named contract and no call-site adoption; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Let the fixed chart successor recover its own exact stable chart declaration, acknowledged managed-cluster
handle, and one-use freshly serviced readiness observation without reconstructing the producer's backend package.

#### Deliverables

- The neutral execution descriptor retains the current node's chart declaration only when the admitted plan
  projected one; a rank-2 opener reconstructs the nominal chart resource for that exact node.
- The successor rebinds the acknowledged cluster settlement from the invocation carrier at its exact planned
  resource type and validates the canonical cluster package without accepting a caller-selected backend origin.
- The invocation-owned service performs the fresh backend probe and returns its nonce-bound observation version;
  `ClusterReadiness` is reconstructed lexically as a one-use dependency probe over the carried managed handle.
  The reconstruction function `withRecoveredClusterReadiness` is reachable only from `Cluster.Backend`'s opener:
  no exposed module of `hostbootstrap-core` exports it, so no caller can turn a managed cluster handle, or the
  handle `withClusterReadinessResourceHandle` projects from a consumed readiness, into fresh readiness.
- Missing declaration, unacknowledged cluster settlement, package substitution, duplicate service, replay,
  expiry, zero version, or a second readiness use refuses before chart effects.

#### Validation

`ReconcileSpec`, `ClusterBackendSpec`, `ClusterReconcileSpec`, and compile-fail fixtures cover exact projection,
fresh successor recovery, one-use behavior, every mismatch, and non-escape. The unexported-producer deliverable
rests on Sprint 16.10, which moves `withRecoveredClusterReadiness` into the hidden
`HostBootstrap.Cluster.Observation.Internal` and registers the `ImportRecoveredClusterReadiness.hs`
compile-fail fixture. The sprint closes when that fixture and the chart wire cases in Remaining Work exist and
pass and the complete core gate passes.

On 2026-08-22 focused coverage passed for exact execution, chart application, replay, and route substitution,
and the complete core gate passed 2,429/2,429 with `--ghc-options=-Werror`. The execution descriptor retains the
exact optional chart declaration, the successor rebinds only its acknowledged carried cluster settlement, and its
live service returns a nonce-bound fresh readiness version and owns the exact chart effect transaction.

Dated evidence, 2026-12-03: the `LifecycleDependencySpec` case "bundle and package decoders name each canonical refusal" now
verifies a response from `renderRuntimeDependencyChartResponse` against another call digest, another package, the
outcome `deleted`, a zero-padded re-framed copy, a 3-field wire and a `v2` domain, each asserting its exact refusal, and
asserts the `runtime dependency chart request domain mismatch` and commitment-mismatch refusals of
`withRuntimeDependencyChartRequest`; it passed.

#### Remaining Work

None.

### Sprint 24.26: Readiness-gated activated chart/workload adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/docker/Dockerfile`, `demo/chart/`, `demo/hostbootstrap-demo.cabal`, `demo/test/CommandsSpec.hs`,
`hostbootstrap/bootstrap.py`, `tests/python_floor/test_bootstrap.py`,
`core/hostbootstrap-core/src/HostBootstrap/CLI.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Identity/Install.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`
**Production modules**: one demo adopter, the thin Python builder, and twelve existing core boundary modules;
the activated adoption is split across the owners of identity installation, root-only signing, keyless relay,
child execution, service installation, and chart preparation rather than introducing a parallel facade.
**Sprint budget**: one activated chart/workload call-site adoption and no new named contract. The existing
boundary modules are changed only at their fixed entry/fold; no generic signer or activation carrier is added.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Run the demo service only from an exact root-signed immutable activation revision, through the planned,
readiness-gated chart transaction.

#### Deliverables

- The fixed chart successor opens Sprint 24.22's cluster-domain package only after acknowledged producer-node
  sequencing, fresh-reprobes the exact cluster, and keeps `ClusterReadiness` lexical for this one action.
- The action's own `PreparedGate` and Sprint 24.24's planned resource are joined with that readiness; missing or
  mismatched evidence refuses before backend work. The prepared workload retains only an exact lowercase
  activation-revision basename and the backend injects only that basename into Helm.
- One demo call site prepares, runs, observes, and settles Sprint 24.25's transaction, then returns its generic
  `ChangeView` through the existing `Chain` outcome/journal path.
- The demo defines both long-running roles as closed `ServiceProgram`s. Before Helm, it measures the exact image
  and in-image binary, decodes the Production role wire, finalizes the registry, builds the canonical manifest,
  and asks the invocation-local execution service to sign it. Nested frames relay those canonical bytes to the
  root; only the root activation key signs, and only when the plan digest plus exact planned service/effect row
  match.
- The returned signature is adopted through the existing activation installer under the durable data root.
  Docker receives only the independently installed public key. The chart mounts the immutable revision and
  authority store read-only/by exact path and obtains the real Kubernetes pod UID and container restart count.
  Its dedicated service account is bound to a namespaced Role granting only `get` on `pods`, with no `list`,
  `watch`, other verb, or ClusterRole. Deployment pod names are generated, so the grant is not narrowed to the
  pod's own name: the account can `get` any pod in the release namespace whose name it knows.
- After copying a stable project binary, the thin builder invokes one exact private Haskell entry which installs
  or validates the handoff, build, and activation identities. Python never reads, creates, or interprets key
  material, and this entry creates no project configuration.
- `deployChartAction` calls no deployChart, builds no `containerPlan`, and applies no caller-built ConfigMap;
  the chart renders its own ConfigMap from the `serviceConfig` value. The adopter takes its scope
  commitment from `clusterProfileOf projectCfg`, and `prepareDemoServiceActivationFor` derives the activation
  root as `profileDataPath (clusterProfileOf projectCfg) sourceRoot </> "activation" </> "revisions"`. No Phase 22
  sprint is redefined as owning this demo chart mutation.
- The web `Deployment` declares `strategy.type: Recreate`, so a rollout never runs two web pods, each with its
  own process-local accelerator hub, beside each other.

#### Validation

`CommandsSpec` covers readiness/gate/signing/install ordering, both demo lanes, exact chart assets, get-only pod
RBAC (no `list` or `watch`), real restart identity, plan projection, and absence of deployChart. Core
activation, relay, identity-install, lifecycle-dependency, and workload tests cover canonical signing, exact
policy, key separation, bounded protocol v2, basename validation, and refusal. `test_bootstrap` covers the
post-copy private entry without config initialization. Core, Python, and demo host-static gates must pass before
live acceptance. The sprint closes when the comment corrections in Remaining Work land, the `chartValues`
refusal, role-digest, and `Recreate`-strategy `CommandsSpec` cases exist and pass, and the demo host-static gate
passes.

On 2026-08-23 the complete core gate passed 2,442/2,442 under `-Werror`, the complete demo suite passed 142/142,
all 231 Python tests passed, and Ruff, Black, MyPy, and the changed-file Fourmolu check were clean. Sprint 24.30
retains the separate live activation evidence.

Completed 2026-12-08: the chart, Dockerfile, and Cabal comment corrections landed in `demo/chart/values.yaml`,
`demo/chart/Chart.yaml`, `demo/chart/templates/service.yaml`, `demo/chart/templates/deployment.yaml`,
`demo/docker/Dockerfile`, and `demo/hostbootstrap-demo.cabal`, together with the `deployChartAction` Haddock and
the unread `image.repository` and `image.tag` values removed. `chartValues` now returns an `Either`,
`deployChartAction` refuses with the typed `Left` before activation or any backend work, and `declaredChartStep` binds that refusal text in place of the values digest. The web `Deployment` declares
`strategy.type: Recreate`. `CommandsSpec` gained the Recreate-strategy case and the equal-listener-port
`chartValues` refusal case, and the jointly finalized specification-digest case now asserts
`roleCodecSpecDigest roleCodec == projectCodecSpecDigest codec` for the Web and Accelerator role codecs (the
exact changed-digest and changed-scope `Left` texts were already asserted by the envelope case). The complete demo
suite passed 279/279 under `-Werror`, and `fourmolu --mode check` was clean on the changed Haskell files.

#### Remaining Work

None.

### Sprint 24.27: Exact worked-demo reverse command adoption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrap.Command`, `HostBootstrap.Command.LifecycleEntry`,
`HostBootstrap.Cluster.Backend`, `HostBootstrap.Lifecycle.ResourceRecord`, `HostBootstrap.Reconcile`,
`HostBootstrap.Teardown` (6; cap 6)
**Sprint budget**: one reverse-command call-site adoption and no new named contract; at most 400 production
Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/operations/demo_runbook.md`

#### Objective

Adopt exact chart cleanup in the shared demo `down`/`destroy` command from retained teardown
plan/frame/journal authority, without pretending `TeardownAction` receives a forward `StepExecution` package.

#### Deliverables

- The one Production reverse-command entry consumes Phase 17's exact `TeardownPlan`, current frame, command
  intent, cursor, and reconstructed `ProjectPlan`; it never accepts or reconstructs `PlanExecutionPackage`.
- The exact `LocalWork` operation key projects only its plan-owned chart resource. Cleanup reads that resource's
  canonical protected record, verifies its plan digest, frame, and resource identity, and derives the Helm
  release and namespace only from the verified chart projection.
- Child-first forest order runs authenticated chart removal before the owning frame's cluster cleanup. Existing
  declared provider/share/alias reverses remain reachable only through their exact projected `LocalWork` node.
- Missing ownership is retained as foreign; malformed, stale, wrong-plan, wrong-frame, and wrong-resource records
  fail before Helm. A verified released tombstone converges without a second mutation.
- Both the Production driver and the Harness destroy driver use the same record-authenticated chart rule, while
  `down`/`destroy` continue to omit the canonical durable root from their removal sets.

#### Validation

`ProjectPlanSpec` and `CommandsSpec` cover retained-plan command entry, exact operation/record/chart stages,
absence of forward-package use, and the established child-first/down/destroy projections. Resource-record,
cluster-workload, teardown, and compile-fail suites cover mismatch refusal, idempotent cleanup, ordering, and
non-forgeability. Core and demo host-static gates must pass. The one-adoption/module/line budgets are checked.

Completed 2026-08-22: the focused core and demo source-shape gates passed; the full core host-static gate passed
2,429/2,429 and the complete demo suite passed 139/139 under `--ghc-options=-Werror`. The implementation adds
no named contract, keeps the single Production reverse-command entry, and remains below the 400-line budget.

#### Remaining Work

None. The sealed root reverse entry lends its reconstructed exact plan to each opaque local-work callback. A
chart node can therefore open only the record named by its plan digest, frame, and resource key; only a verified
owned record reaches Helm, and a verified released record is already converged. No forward execution package or
caller-selected chart identity enters reverse execution. The authenticated reverse child derives the exact
Production or `harness:<run-id>` lifecycle profile from its verified handoff binding, executes retained cluster
release in the child frame, and classifies a callback-free non-core node as foreign-retained rather than as a
successful release.

### Sprint 24.28: Exact demo forward-child projector [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/app/Main.hs`,
`demo/test/CommandsSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrapDemo.Commands`, `Main` (2; cap 3)
**Sprint budget**: one demo projector call-site adoption and no new named contract; at most 400 production
Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/binary_context_config.md`,
`documents/architecture/composition_methodology.md`, `documents/architecture/generic_project_model.md`,
`documents/architecture/hostbootstrap_core_library.md`, `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

Install the exact project-owned forward-child projector after every projected provider, cluster, chart,
guest, and reverse consumer is exact.

#### Deliverables

- `demoForwardChildPlan`, its chain-at-context/payload helpers, and `validateDirectParentLift` form the sole
  demo projector; `Main` installs it exactly once with `addForwardChildPlan`.
- The completed projector proves only the retained ancestry prefix and unique immediate parent→child edge, not
  whole child-plan/descent equality. VM/VM-container ancestry edges remain exact; child-local graphs may differ
  below the child.
- The selected Direct container edge alone may rebase one writable durable source to its unchanged absolute
  target (source=target in the child plan) while preserving image, arguments, remove, socket, target, read-only,
  placement, and config delivery. For `ViaContainer`, canonical payload equals `cdPayload`; root→VM has no ConfigDelivery.
- The exact package retains topology evidence, `LiftContext`/invocation route, canonical authenticated protocol
  payload, and `HandoffBindingInput`, never an actual `HandoffBinding`, independently selectable executable, or
  `SelfRef`; it derives a ConfigDelivery-stripped Process route and adds no `Cluster.Lifecycle` compatibility export.
- `Main`'s argv pre-parser for the Direct cluster release is not part of this projector; Sprint 24.71 deletes it.

#### Validation

`CommandsSpec`, `Main` source guards, and the core projector compile-fail fixtures cover Production/Harness
scopes, VM and Direct topologies, exact immediate-edge semantics, the sole Direct rebase, payload cases, hidden
package fields, and no compatibility export. The sprint closes when the lift-placement and projected-durable
cases in Remaining Work exist and the demo host-static gate passes. The one-adoption/module/line budgets are
checked.

Completed 2026-08-22: `Main` retains its expected projector-installation hash
`7956057055b30b02f534eaa147dbef0d01756445e0d56148ecc259bbb0a794cb`; the focused behavioral gate covers the
root→VM, VM→container, Direct, Harness, foreign-edge, and wrong-lift paths; and the complete demo suite passed
140/140 under `--ghc-options=-Werror`. The implementation adds no named contract and remains below 400
production Haskell lines.

The installed scope-polymorphic projector proves the retained ancestry prefix and unique immediate edge,
rebuilds the child-local graph from the narrowed config, admits only the exact Direct durable-source rebase,
and yields no binding, executable, `SelfRef`, or compatibility export.

Completed 2026-12-08: `validateDirectParentLift` now also requires the lift's container placement to equal the
canonical child route's, and `ProjectedDurable` carries the distinct `GuestDescriptorRoot` and
`ChildDurableSource` newtypes in `demo/src/HostBootstrapDemo/Commands.hs`, so a transposition at the
`demoForwardChildPlan` construction site no longer compiles. `CommandsSpec` gained the placement case (the
canonical Direct lift with `clPlacement = ProviderGuestContainer` is refused with the exact `Left`) and a
projected-mount case that asserts the source and target for a descriptor root that differs from the source path.
The complete demo suite passed 280/280 under `-Werror`, and `fourmolu --mode check` was clean. No core file was
edited and `demo/app/Main.hs` is unchanged.

#### Remaining Work

None.

### Sprint 24.29: Authenticated derived-image adoption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/docker/Dockerfile`,
`core/hostbootstrap-core/test/CLISpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrap.Command`, `HostBootstrapDemo.Commands` (2 Haskell modules; cap 3;
`demo/docker/Dockerfile` is a build input)
**Sprint budget**: the VM and Direct image-build call-site adoption and no new named contract; at most 400
production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/build_release.md`,
`documents/operations/demo_runbook.md`

#### Objective

Build the demo image only through the authenticated project-owned build protocol after the exact plan/projector
and published-base provenance boundaries close.

#### Deliverables

- Both demo build lanes consume an authenticated clean source/build identity, a freshly resolved published-base
  repository digest, and the canonical Dockerfile/context projection. The Direct lane fixes its executable and
  context locally; the VM lane measures the installed guest builder and transfers authority secret files through the
  provider's typed file-transfer route.
- The existing build protocol binds project/spec/config, build nonce, source, coordinator, builder, and frame.
  Each build uses a fresh temporary channel and disables Docker layer-cache reuse. On the VM lane every guest
  secret file, the context archive, the extracted build context, and the builder context are removed on every
  exit path once the first secret is pushed, including a failure during secret push, context transfer, archive
  extraction, builder install, or the build itself. Each removal runs independently, so one failed `rm` does not
  skip the others.
- The binding's specification digest is the jointly finalized Production runtime codec that image
  `check-code` opens. A Harness lifecycle may request the build, but its separately labelled Harness plan codec
  is not substituted for the image entrypoint's specification.
- Every derived build retains `--pull`, uses the within-run repository digest resolved in Sprint 24.4, and runs
  the image's warning-clean `check-code`; a stale local base cannot satisfy the result.
- Image-build `check-code` accepts only the fixed BuildKit channel/verification/coordinator/config secret mounts
  and the selected builder supplied as the read-only `hostbootstrap-builder` named build context, canonically
  validates the sibling image config, measures `/workspace/demo` and the running installed builder,
  verifies the signed grant, and consumes its at-most-once `CheckCodePhase` authority before the project hook.
- No environment, argv, Dhall field, source file, or durable project file transports build authority. The
  Dockerfile installs the coordinator-selected, source-built builder from the named build context and the config
  from a secret, and authenticates the warning-clean gate. It then compiles the in-image Cabal product
  warning-clean and checks only that the product is non-empty (`test -s`), and materializes the digest-bound
  builder bytes, not the in-image product, as the export-stable runtime executable. Runtime provenance rests on
  the signed builder digest; the in-image build proves that the image's sources compile, not that the runtime
  bytes equal them.

#### Validation

`BuildAuthoritySpec` and `CommandsSpec` cover authenticated signing/verification, digest identity, at-most-once
phase use, `--pull`, `--no-cache`, published digest resolution, fixed secret delivery, warning-clean stage
ordering, malformed/cross-project/replacement refusal, and absence of Dockerfile config minting. The sprint
closes when the VM secret-cleanup cases in Remaining Work exist and the core and demo host-static gates pass.
The adoption/module/line budgets are checked.

Completed 2026-08-22: `BuildAuthoritySpec` passed 28/28, the focused demo BuildKit adopter passed, the full core
host-static gate passed 2,429/2,429, and the complete demo suite passed 141/141 under
`--ghc-options=-Werror`. No named contract was added; the two-module implementation plus Dockerfile remains
below 400 production Haskell lines.

Both derived-image lanes resolve and pull the published base, sign a fresh source/config/builder binding,
deliver authority material through transient BuildKit secrets and the measured builder through a read-only named
build context, and run authenticated `check-code` before compiling the in-image source build and exposing the
digest-bound authenticated builder as the runtime image binary. `CommandsSpec` also proves that both lifecycle
scopes bind image authority to the exact finalized Production runtime specification measured by that entrypoint.
Ordinary host developer `check-code` remains a config-gated local action.

Completed 2026-12-08: the VM lane's guest operations moved behind the `VmBuildGuest` record in
`demo/src/HostBootstrapDemo/Commands.hs`, and `withVmBuildGuest` opens its cleanup bracket before the first secret
push. Each guest path is recorded before its push begins, so a failed or partial push is removed too, and the
extraction, builder-install, and build steps record the context archive, extracted context, and builder context.
Each removal runs as its own guest command, failures are collected, and they are raised after all have run (or
reported on stderr beside the original exception when the lane itself failed). `CommandsSpec` drives it with a
recording fake and covers success, a failed third secret push, extraction, builder install, the build, and a
failed first `rm` that must not skip the others. The complete demo suite passed 281/281 under `-Werror`, and
`fourmolu --mode check` was clean. `documents/engineering/build_release.md` states the every-exit-path cleanup.

#### Remaining Work

None.

### Sprint 24.30: Production recursive-lifecycle acceptance [Done]

**Status**: Done
**Implementation**: no production change; evidence in this phase and
`documents/operations/demo_runbook.md`
**Production modules**: none (0; cap 3)
**Sprint budget**: no new named contract, no call-site adoption, and zero production Haskell lines; this is the
separate live-substrate confirmation of the preceding host-static changes.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`,
`documents/engineering/testing.md`, `documents/architecture/composition_methodology.md`

#### Objective

Confirm the proof-complete recursive lifecycle command through the real Production demo consumer.

#### Deliverables

- Acceptance starts only after Sprints 24.3–24.29 and the demo static gate are green; it introduces no fallback
  interpreter, authority injector, compatibility export, test-only lifecycle route, or production code.
- Fresh Production `project up` traverses every declared frame through Phase 17's root-coordinated storeless
  frame executor and reaches exact provider, cluster, workload, service readiness, and read-only endpoint
  assertions.
- One exact demo owner receives distinct runtime-assigned loopback ports for its registry, web, and S3 store
  listeners without candidate scanning, retry-on-collision, or operator configuration. On the Incus-backed
  `linux-cpu` realization `acceleratorPlacementForContext` selects `InClusterDaemon`, so no host-accelerator
  listener exists there; the host-accelerator listener belongs to the Apple Silicon and Windows/WSL2 acceptance
  runs. Every probe uses the endpoint resolved for its own exact service and generation. The lower
  cluster-lifecycle phase's live gate separately proves concurrent same-listener allocation in one Docker
  namespace.
- Production `project down` and root-only `project destroy` drive Sprint 24.27's shared child-first reverse
  route, remove only owned state, and preserve the canonical durable-root sentinel required by each command
  contract. This realization has no Direct lane; reporting Direct physical release as `Unsupported` belongs to the
  NVIDIA acceptance run.
- Dated evidence records host/OS/architecture, tool versions, published base and derived image identities,
  exact command results, and audited provider/cluster/workload/durable-root end state.

#### Validation

On fresh linux-cpu, pass `cabal build all` and
`cabal test hostbootstrap-demo-test --ghc-options=-Werror` from `demo/` and the core host-static gate from
`core/`; prove the live demo's distinct authenticated service endpoints; then run
`hostbootstrap run -- project up`, `hostbootstrap run -- project down`, and
`hostbootstrap run -- project destroy`. Record evidence only after every command exits as specified, owned
infrastructure is absent, and durable-root assertions pass. Phase 17
retains only its host-static process gate; Phase 19 retains its separately owned Harness/interruption gate.

#### Remaining Work

None. Completed 2026-08-24 on the disposable `hostbootstrap-phase24-cpu-host` gate host: Ubuntu 24.04.4 LTS,
Linux 6.8.0-138-generic x86_64, Incus 6.0.0, Docker 29.1.3, Python 3.12.3, GHC 9.12.4, Cabal 3.16.1.0, and
`hostbootstrap` 0.1.0. Fresh Production `project up`, `project down`, and root-only `project destroy` each
exited successfully; the sequence reached distinct runtime-assigned registry, web, and MinIO loopback
endpoints, retained the durable sentinel through both reverse verbs, and removed the owned provider after
Destroy. The separately owned lower cluster-lifecycle live gate supplies the concurrent same-listener
allocation proof.

### Sprint 24.31: The guest bootstrap and the guest alias driver [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/docker/Dockerfile`, `.dockerignore`,
`core/hostbootstrap-core/src/HostBootstrap/Ensure/Docker.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Ensure/GuestBootstrap.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Lift.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Alias.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Ownership.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Dependency/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Ownership/Shipped.hs`,
`core/hostbootstrap-core/test/ProviderAliasSpec.hs`,
`core/hostbootstrap-core/test/OwnershipShippedSpec.hs`,
`core/hostbootstrap-core/test/GuestBootstrapSpec.hs`,
`demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/ownership_invariant.md`,
`documents/operations/demo_runbook.md`

#### Objective

Establish the project binary inside a pristine guest through the one guest-bootstrap vocabulary, publish the
exact provider/share dependencies, and let the guest alias hold and release its four ownership clauses through
the shipped project binary.

#### Deliverables

- The pristine-guest bring-up consumes the closed guest bootstrap vocabulary the
  [ensure-reconcilers phase](phase-8-ensure-reconcilers.md) owns: five ordered, separately probeable steps,
  each an argument vector, ending with the binary installed where the lift expects it.
- Because the step is probe-first, a re-run of a partially bootstrapped guest completes the steps that are
  outstanding instead of repeating the ones that are not.
- Linux Docker readiness includes the separately packaged Buildx plugin. Authenticated build #3 consumes one
  coordinator-created, `.hostbootstrap`-free core-plus-demo archive: the bytes hashed locally are the exact bytes
  transferred to and built inside the guest, and the builder digest has one canonical unprefixed form.
- With the binary established there, the guest alias holds its four clauses through the ownership seam,
  over the shipped row addressed at that frame — so the alias's identity is still read by the kernel that
  owns the object, and it is read by this binary.
- The reverse adapter consumes `RetainResource` on Down without releasing the alias or its ownership row;
  Destroy consumes `ReleaseResource` and gives back the exact link after child teardown.
- The shipped row stages the symbolic link and binds that exact device/inode identity in the durable record
  before atomic no-replace publication. Linux publishes a second name with `link(2)`; Darwin moves the same
  bound inode with `renamex_np(RENAME_EXCL)`, because APFS does not admit a hard link to a symbolic link.
  Both the bound-staging and bound-published interruption windows resume without adopting a pathname.
- The alias's durable record uses the shared record vocabulary, so a record written in a guest is readable
  by the host frame that owns the share.
- This is the sprint in which a frame crossing carries an ownership transaction for the first time, so it
  is where that row earns its live confirmation.
- The copy-source action runs only after the guest binary build, retains the VM descent, publishes the exact
  Provisioned share member and its closed runtime commitment after alias success, and forwards provider plus
  provider-share commitments as one bounded canonical bundle. The child rebinds each exact receipt through a
  distinct nonce-bound live service before cluster preconditions.
- Incus share readiness requires the declared guest target itself to be a writable `virtiofs` mountpoint before
  alias publication or child descent; a writable directory in the guest's underlying source tree is not share
  readiness and cannot race Docker's bind-source resolution. The owned share transaction activates a newly
  attached VM disk through one identity-checked restart before it binds and publishes that share.
- The VM provider publishes Running from its actual absent acquisition predecessor. The alias operation key is
  the full provider/share relation declared by the plan, and forward ordering remains bootstrap → shipped alias
  → provider/share dependency publication → child entry.
- Lifecycle routes place Lima's `--workdir` flag before the instance operand, matching Lima 2.x's command
  grammar instead of forwarding that flag to the guest shell. Harness reverse restores access only on
  non-symlink descendants of its exact virtiofs run share; it never attempts to chmod the Lima mountpoint.

#### Validation

`GuestBootstrapSpec`, `ProviderAliasSpec`, `OwnershipShippedSpec`, provider-dependency tests, and
`CommandsSpec` cover the five-step probe-first plan, Buildx readiness, deterministic build bytes, exact
provider/share bundle, full alias relation, ordering, settlement, retry, replacement-safe release, and shipped
POSIX ownership behavior. The complete core and demo host-static gates must pass. The live confirmation starts
from the retained pristine-guest state, creates the alias, completes child cluster descent, proves the alias
survives provider stop/restart, and releases it while the durable share remains intact.

On 2026-08-26, macOS arm64 passed the complete warning-clean core gate at 2,474/2,474 in 357.86 seconds,
`cabal build all` from `demo/`, and the complete warning-clean demo gate at 145/145.

#### Remaining Work

None. On 2026-09-09, the current core and demo gates pass, and the fresh Windows/WSL Production
Up/Down/Destroy sequence passes. After Down and a cold restart, the alias retains device/inode
`2096:217048`, the exact target, and the exact ownership-record hash. Destroy releases the alias row
and removes the provider while preserving the host marker. Sprint 24.42 records the commands,
timings, image digest, and terminal audit.

Dated evidence on 2026-08-26 on macOS 26.5 arm64 with Lima 2.1.2, GHC 9.12.4, Cabal 3.16.1.0, and
`hostbootstrap` 0.1.0. The fresh Apple/Lima Harness run bootstrapped the project binary and Docker 29.1.3 in
each of four pristine guests, published the guest alias, completed child cluster descent, survived the
engine-owned same-run Destroy/recreate boundary for both variants, and released the provider on terminal
Destroy. Run `run-3ed8c816cf5d0` (`hello-world`) and run `run-3efa98a88f190` (`hello-universe`) contributed
five passing assertions each to the exact `10/10 passed` report. The terminal audit found no Lima instance,
generated sibling config, Harness durable root, or live accelerator ownership state; the operator test config,
project authority store, and build caches remained.

The earlier live evidence for the Incus path also remains part of this sprint's gate: on 2026-08-24, a fresh
Ubuntu 24.04 linux-cpu/x86_64 Incus run bootstrapped the project binary
inside a pristine guest, attached the exact host `.data` root as writable `virtiofs`, and completed cluster
descent. Before and after an explicit provider stop/start, `/var/tmp/hostbootstrap-demo-data` resolved to the
same owned host root, a write marker remained readable, and both installed activation-revision digests were
unchanged. Root-only `project destroy` then deleted the provider while preserving that durable root and marker.

### Sprint 24.32: Chart-declared service activation frame [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`,
`HostBootstrapDemo.Commands` (3; cap 3)
**Sprint budget**: no new named type and no lifecycle call-site adoption; at most 400 production Haskell
lines. The existing chart declaration gains one exact canonical field.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/operations/demo_runbook.md`

#### Objective

Make the derived service-runtime frame part of the exact plan-authored chart workload rather than asking a
later signer to infer it from the chart execution frame or mounted configuration bytes.

#### Deliverables

- `declaresChartWorkloadResource` retains the exact derived service activation frame beside workload identity,
  role, and effects; empty frames refuse during plan validation.
- `ChartWorkloadResource` and the neutral execution package carry that field without exposing a constructor or
  manufacturing it at reconciliation time.
- The canonical plan format hashes the activation frame, and the strict structural reader admits the
  corresponding ten-field chart record.
- The demo derives the declared frame through the same `renderServiceConfigForContext` projection used to
  render the mounted service wire and Helm values.

#### Validation

`ProjectPlanSpec` proves exact projection and that changing only the activation frame changes canonical bytes;
`CommandsSpec` proves the demo declaration consumes the same derived frame. Run the warning-clean core build,
focused plan gate, complete demo gate, and Sprint 24.30 live acceptance.

#### Remaining Work

None. Completed 2026-08-23. The warning-clean core build, focused `ProjectPlanSpec`, container
`fourmolu`/`hlint`, focused `CommandsSpec` 58/58, complete demo 142/142 gate, and repeated aggregate core gate
at 2,446/2,446 pass. The fresh linux-cpu run retained the exact declared activation frame through rooted
authorization and created its immutable activation revision before Helm entered the workload transaction.

### Sprint 24.33: Exact rooted activation-placement authorization [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/test/ChainSpec.hs`
**Production modules**: `HostBootstrap.Command.LifecycleEntry`, `HostBootstrap.Lifecycle.RootedPlan` (2; cap 3)
**Sprint budget**: no new named type and one activation-signing call-site correction; at most 200 production
Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/operations/demo_runbook.md`

#### Objective

Authorize activation only from an exact chart declaration in the admitted root or child-plan catalog, using
the service-runtime frame that declaration owns.

#### Deliverables

- The root derives one closed `(activation frame, plan digest, service, permitted effects)` placement from each
  admitted chart resource in the root plan and recursively admitted child plans.
- Signing requires the manifest frame to select exactly one placement and then requires exact plan digest,
  service, and filtered service-effect equality before the existing activation policy and broker can run.
- A lifecycle-plan frame without a chart-declared activation placement is not authority, and duplicate
  activation frames refuse rather than selecting one.

#### Validation

A `ChainSpec` source-shape case pins the code fragments of catalog-wide derivation and the manifest comparison;
it is not refusal coverage. The sprint closed when the behavioural placement cases below existed and
passed in the warning-clean core host-static gate.

On 2026-08-23 the warning-clean build, focused Chain gate at 46/46, and repeated aggregate core gate at
2,446/2,446 passed. In the fresh linux-cpu run the root accepted the chart-declared service frame, published its
signed immutable activation revision, and invoked Helm; no lifecycle frame or mounted config bytes supplied
signing authority.

On 2026-12-03 the placement selection left `signActivation` as the pure `selectActivationPlacementKernel` in
`HostBootstrap.Activation` (pinned in `SealedExportInventory`, called by `signActivation` before the policy and broker, and
named in the `ChainSpec` source guard), and the `ChainSpec` group "activation placement selection" asserts the exact
`ActivationManifestInvalid` message for an absent frame, a duplicated frame, a wrong plan digest, and a wrong service or
wrong filtered effects, plus `Right ()` for the exact placement.

On 2026-12-08 the root-plus-catalog derivation left `LifecycleEntry` as `admittedActivationPlacementsKernel` in
`HostBootstrap.Lifecycle.RootedPlan`, which `signActivation` now calls with the admitted catalog. The `ChainSpec` cases
"a child plan's declared placement is the one placement the catalog admits" and "a root plan and an admitted child plan
declaring one frame refuse as duplicates" build a genuine two-level catalog through `TeardownSpec`'s nested fixture
(the `recursive-activation` and `recursive-activation-duplicate` variants of the recursive fixture). The first asserts
exactly one derived placement with the child's frame, service, effects and plan digest, accepted by the selection and
refused on a foreign digest; the second asserts two derived placements for one frame with distinct plan digests and the
exact duplicated-frame refusal. A single plan that declares one activation frame twice is already refused at plan
admission (`PlanResourceBindingMismatch` "service activation frame"), so the cross-plan duplicate is the case only
the catalog-wide derivation can see. The warning-clean focused `ChainSpec` and `AuthoritySpec` gates passed 486 of 486.

#### Remaining Work

None.

### Sprint 24.34: Docker-host durable-root projection [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/ClusterConfig.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/ClusterConfigSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.ClusterConfig`, `HostBootstrapDemo.Commands` (2; cap 3)
**Sprint budget**: no new named type and one cluster-config call-site adoption; at most 200 production Haskell
lines. The existing owned guest alias becomes the canonical Docker-daemon mount source.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/operations/demo_runbook.md`

#### Objective

Render the Kind node's durable bind from the path interpreted by the Docker daemon rather than from the
project container's in-frame durable path.

#### Deliverables

- The exact cluster config keeps its state and config artifacts under the plan-owned in-frame durable root.
- Kind `extraMounts.hostPath` uses the existing owned Docker-host alias, whose target is the provider-shared
  durable root, while `containerPath` remains `/var/lib/hostbootstrap-demo-data`. On the Direct nvkind lane the
  source is the Docker-reported bind source of the project container's profile data destination
  (`discoverDirectDockerHostDataPath`), validated by `directDurableMountSource`.
- `renderYaml` emits the Docker-visible path as a YAML scalar that Kind parses back to exactly that path, for
  every path `requireCanonicalPath` admits.
- The rendered Kind and nvkind bytes agree with the checked-in topology templates and do not expose a child
  container path to the sibling Docker daemon.
- The Direct durable-bind discovery tolerates an unrelated container that exits between Docker's listing and
  its inspection, so such an exit does not abort `project up` or the Direct teardown. It selects the mount in
  Haskell from Docker's JSON mount list, so a non-ASCII destination path matches.
- The activation revision and service-authority directories created through the project-container mount are
  therefore visible inside the Kind node before Helm admits a workload that requires them.

#### Validation

`ClusterConfigSpec` pins the distinct in-frame state paths and Docker-host mount source. Closure requires these
cases to exist and pass in `cabal test hostbootstrap-demo-test`, then the complete demo gate:

- `ClusterConfigSpec`: Kind and nvkind rendered with a Docker-visible path containing ` #`, `: `, `'`, and `"`
  either produce bytes whose `hostPath` value decodes to exactly that path (the golden text names the quoted
  form) or are refused with a `Docker-host data path` message (the role label Sprint 24.19 owes), matching the
  chosen remedy below.
- `ClusterConfigSpec`: the YAML body of `demo/kind.yaml` and `demo/nvkind-in-cluster.yaml` (the lines after the
  leading `#` comment block) equals `renderExactClusterConfig`'s bytes for `KindDriver` and `NvkindDriver` with
  `durableDockerHostPath`.
- `CommandsSpec`: the pure Direct mount selection over a container listing and per-container inspect results
  skips a container whose inspect reports `No such object`, still refuses a malformed listing, and still
  refuses an absent or duplicated destination.

Dated evidence, 2026-08-24: the fresh Incus-backed Production run mounted the owned guest alias as the Kind
node's Docker-host source; the node saw the immutable web and accelerator activation revisions plus the shared
service-authority directory before both deployments reached `1/1 Running`. The alias remained the same writable
`virtiofs` projection across an explicit provider stop/start.

Dated evidence, 2026-12-03: `requireCanonicalPath` refuses a path holding `#`, `:`, a quote, a backslash, a control character or
leading or trailing whitespace with its role label, so `renderYaml` never emits a path a YAML scalar would not preserve;
`ClusterConfigSpec` asserts those refusals and that the bodies of `demo/kind.yaml` and `demo/nvkind-in-cluster.yaml` equal
`renderExactClusterConfig`'s bytes for both drivers. `discoverDirectDockerHostDataPathAt` now inspects `{{json .Mounts}}`
and selects the destination in Haskell through `directContainerMountSources`, so a non-ASCII destination matches;
`directContainerMountObservation` skips a container whose inspect reports `No such object` and keeps every other failure
fatal; and `CommandsSpec` asserts the non-ASCII selection, the malformed and destination-less lists, the departed container,
and the absent and duplicated destination refusals of `directDurableMountSource`. The demo suite passed (183 of 183).

#### Remaining Work

None.

### Sprint 24.35: Helm 4 rollback and result contract [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/test/FakeCluster.hs`, `core/hostbootstrap-core/test/ClusterBackendSpec.hs`,
`core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Backend` (1; cap 3)
**Sprint budget**: no new named contract and one backend command correction; at most 100 production Haskell
lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`,
`documents/operations/demo_runbook.md`

#### Objective

Invoke Helm's supported rollback-on-failure contract without a deprecation warning, and classify Helm 4's
first-install status record without weakening the exact captured-command boundary.

#### Deliverables

- The chart reconcile command requests `--rollback-on-failure` and retains its explicit `--wait` readiness
  boundary.
- Successful Helm and Kubectl calls remain required to return an empty stderr stream; the backend does not
  weaken exact command-result classification to hide warnings.
- A first install is accepted only when Helm 4's exact install announcement is accompanied by the matching
  release name, deployed status, revision 1, and `Install complete` description. The prior supported install
  phrase remains admitted, while an incomplete status record is refused.
- The fake backend accepts only the supported command vector, so a return to the deprecated flag breaks the
  focused static gate, and it emits Helm 4's status shape so classifier drift breaks the workload gate.
- The live linux-cpu acceptance records Helm's version and reaches the Ready workload without a command warning.

#### Validation

`ClusterWorkloadSpec`, through `FakeCluster`'s single accepted `upgrade --install ... --rollback-on-failure
--wait` vector, covers the exact chart reconcile vector, the Helm 4 first-install record, and refusal of an
incomplete record (`an incomplete Helm 4 install result is refused`); `ClusterBackendSpec` carries no Helm case.
Closure additionally requires a `ClusterWorkloadSpec` case in which `FakeCluster` answers a first install with
the prior `Release "<release>" has been installed` phrase and the chart reconcile reports a first install.
Run the warning-clean core build, focused backend gates, and complete core gate.

Dated evidence, 2026-08-23: the warning-clean core build, focused `ClusterBackendSpec` 32/32 and
`ClusterWorkloadSpec` 10/10 gates, complete core 2,446/2,446 gate, and governed-doc 2/2 gate pass. A fresh
linux-cpu run using Helm 4.2.3 settled the first-install status record without stderr and reached a 1/1 Ready
`hostbootstrap-demo-web` pod.

Dated evidence, 2026-12-03: `FakeCluster.armHelmLegacyInstall` makes the first `upgrade --install` answer only
`Release "<release>" has been installed`, and `ClusterWorkloadSpec` case "the prior Helm install phrase still settles a
first install" asserts `Right (Changed Created)`, exercising `classifyHelm`'s `installed` branch; the group passed 11 of 11.

#### Remaining Work

None.

### Sprint 24.36: Plan-authored standalone service activation placements [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`,
`HostBootstrap.Command.LifecycleEntry` (3; cap 3)
**Sprint budget**: no new named type and one standalone declaration field; at most 240 production Haskell
lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/composition_methodology.md`,
`documents/architecture/hostbootstrap_core_library.md`

#### Objective

Let any exact plan step declare one service activation placement without pretending that every service is a
Helm-owned chart workload.

#### Deliverables

- `declaresServiceActivation` retains one exact activation frame, role, and non-empty unique effect row on an
  ordinary opaque `Step`; it does not retain runtime measurements or signing authority.
- Canonical plan format version 7 hashes a structurally exact standalone-activation list for every step.
- Admission rejects empty fields, duplicate effects, more than one standalone declaration per step, and an
  activation frame reused by either a chart or another standalone declaration.
- The rooted signing catalog derives placements from chart and standalone declarations in admitted root and
  child plans, then preserves the existing exact frame, plan-digest, role, and effect comparison.

#### Validation

`ProjectPlanSpec` proves canonical sensitivity (`service activation placements are exact canonical plan
declarations`) and chart-versus-standalone collision refusal (`service activation frames are unique across
chart and standalone declarations`). Closure requires one `ProjectPlanSpec` case per remaining admission
refusal of `validateServiceActivationDeclarations`, each asserting the exact `withProjectPlan` result, then the
warning-clean core build and complete core host-static gate.

Dated evidence, 2026-08-23: the warning-clean core build, focused three-case canonical/version/collision gate,
complete core 2,448/2,448 gate, and governed documentation gate pass.

Dated evidence, 2026-12-03: the `ProjectPlanSpec` case "standalone service activation declarations refuse every malformed
shape" asserts the exact `PlanResourceBindingMismatch` for an empty frame, an empty role, effects `[]`, `["a", "a"]` and
`[""]`, two activation declarations on one step, and two standalone steps declaring one frame; it passed.

#### Remaining Work

None.

### Sprint 24.36a: Far-frame recorded exposure observation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Shipped.hs`,
`core/hostbootstrap-core/src/HostBootstrap/CLI.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`,
`core/hostbootstrap-core/test/ClusterShippedSpec.hs`, `core/hostbootstrap-core/test/Spec.hs`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Cluster.Shipped`,
`HostBootstrap.CLI` (3; cap 3)
**Sprint budget**: one opaque exposure-observation result and one read-only frame transaction; at most 400
production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`,
`documents/architecture/composition_methodology.md`

#### Objective

Re-observe one recorded cluster service exposure inside the exact provider frame that owns its Docker engine,
without carrying a child-frame runtime witness into its parent.

#### Deliverables

- `HostBootstrap.Cluster.Backend` opens the protected exposure row for the exact cluster, refuses absent,
  pending, malformed, conflicting, or duplicate service facts, and re-observes the recorded relay's exact
  identity and loopback port mapping before returning the requested host port. The observation creates
  nothing: a state directory without `store.identity` is reported as `the exact exposure record is absent`
  before any store is opened.
- `HostBootstrap.Cluster.Shipped` defines one bounded, closed, read-only request and response vocabulary for
  that observation. The request admits only an absolute POSIX state path, a valid cluster name, and one
  bounded service name; the response contains no Docker handle, ownership witness, or credential. The crossing
  is the unauthenticated frame-child transaction of `HostBootstrap.Handoff.Transaction`: the payload carries
  no authority, so the vocabulary admits observations only.
- The near-side function crosses only through `withFrameChildTransaction` and one already-derived lift
  context; its capability-restricted wrapper projects that context from the exact `ProviderCapability`.
  Providers whose lifecycle owns the route directly, including WSL2, supply the plan-selected provider lift.
  The far-side interpreter derives its host configuration locally and performs the backend observation there.
- The frame-child dispatcher distinguishes this request by its closed prefix and otherwise delegates to the
  shipped ownership interpreter, preserving one child entry surface. The CLI and the test driver run that one
  dispatcher, so the crossing case exercises the production code.
- Focused tests cover canonical round trips, malformed and oversized refusals, wrong-identity and wrong-port
  rejection, exact service selection, interpreter fall-through, and child-process observation.

#### Validation

Run the warning-clean focused `ClusterBackendSpec` and `ClusterShippedSpec` gates, then the complete
warning-clean core host-static gate and governed-documentation gate. Closure required the cases named below to exist and pass on every gate host, Windows included, under `cabal test all`
from `core/`.

Dated evidence, 2026-08-26: `ClusterBackendSpec` passed 37/37, `ClusterShippedSpec` passed 8/8, the
public-consumer bind boundaries passed 2/2, the complete warning-clean core gate passed 2,474/2,474 in 430.34
seconds on macOS arm64, and the governed-documentation gate passed 2/2.

On 2026-12-08 the far-frame observation was made host-portable and non-creating. `observeRecordedClusterExposure`
now returns `the exact exposure record is absent` when `<state>/store.identity` is missing, before any store is opened
(the `ClusterBackendSpec` case "observing a recorded exposure creates nothing and names an absent record" asserts the
exact `Failure` for a non-existent and for an empty state directory, that neither gains an entry, and that the fake
cluster recorded no mutation). `HostBootstrap.Cluster.Shipped` exports `encodeShippedClusterExposureResponse`, and the
`ClusterShippedSpec` case "only a canonical bounded port is a response" asserts the decoded port for the canonical
response and the exact invalid-port refusal for `0`, `65536`, `041000`, and `41000` followed by a newline, plus the
exact foreign-prefix refusal. The three rows of the declared family `ClusterShippedSpec` / "the far-frame observation"
assert the exact absent text through the far interpreter and through a real frame-child process on every host that
admits an absolute POSIX state path, and re-observe a recorded `FakeCluster` exposure through a local frame child,
asserting its exact recorded host port and refusing an unrecorded service. A Windows host has no path that is both
POSIX-absolute and absolute under the native rule, so there those rows are declared in `CoverageManifest` and assert the
far side's actual `not absolute` refusal instead of accepting it beside the absent text. The module Haddock now names the
unauthenticated frame-child transaction and the observation-only vocabulary. The focused `ClusterShippedSpec` gate
passed 17 of 17, the `ClusterBackendSpec` recorded-observation group passed 5 of 5, `AuthoritySpec` passed 417 of 417
with the new export pinned, and the governed-documentation gate was re-run.

#### Remaining Work

None.

### Sprint 24.37: Accelerator service-activation adoption [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract and one additional activation call-site adoption; at most 300
production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/accelerator_daemon.md`,
`documents/operations/demo_runbook.md`

#### Objective

Launch every accelerator placement through the same signed `service run` activation and concrete instance
boundary as the chart-owned web service.

#### Deliverables

- Linux accelerator steps declare their exact daemon activation placement and install a root-signed immutable
  revision for the measured in-cluster image and binary before applying the Deployment.
- The accelerator Deployment mounts the durable activation-revision and service-authority directories and
  supplies their fixed runtime coordinates.
- The pod obtains its own UID through a downward-API `fieldRef` on `metadata.uid` and its exact container
  restart count through the chart-owned runtime service account (`kubectl get pod`) before invoking
  `service run`; neither value is caller-authored configuration.
- Host-resident Apple and Windows accelerator steps declare the same placement, measure the copied daemon
  executable, install its verification key and activation revision beside durable state, and mint a fresh
  invocation nonce for each detached process.
- Before root descent, the rooted coordinator installs its already-admitted activation signer into the exact
  root Chain carrier. Child frames retain their relayed signer, while the same root carrier survives child close
  and supplies only signed grants to post-handoff activation; no signing key crosses a frame or enters plan
  bytes.
- After the deployment child frame closes, the Apple host-resident accelerator step reopens the exact owned
  provider and obtains its capability; the WSL2 route uses its plan-selected provider lift. Both use the
  far-frame observation transaction to recover the accelerator relay's freshly identity-checked loopback port,
  and neither expects the child's cluster runtime package to survive.
- Generated-manifest and chain gates fix the activation declarations, mounts, coordinates, and instance-qualified
  launch shapes.
- The WSL2 exposure probe and the installed activation-key read convert only synchronous failures into a named
  refusal; an asynchronous exception (a user interrupt, a cancelling thread, or `System.Timeout`'s timeout)
  propagates unchanged.

#### Validation

Run focused `CommandsSpec` and `ChainSpec`, the complete demo gate, warning-clean demo build, formatter and
linter checks, and the complete core gate. The worked-demo live acceptance confirms the linux-cpu call site
through a Ready daemon and successful terminal `project up`; hardware acceptance phases confirm the
host-resident and GPU call sites. Closure requires the `CommandsSpec` cases named under Remaining Work, then the
demo host-static gate.

Dated evidence, 2026-08-26: far-frame relay observation is adopted for the Apple and Windows host-resident
daemon launch. `CommandsSpec` fixes the Apple fresh-provider/capability route, the WSL2 plan-selected lift
route, and port-only endpoint consumption and passed 61/61. `ChainSpec` passed 48/48 with the exact root-carrier
signer binding, the complete warning-clean core gate passed 2,474/2,474 in 357.86 seconds, and the complete
warning-clean demo build and 145/145 gate passed on macOS arm64. Each of the four live pristine-image builds
passed the image's in-container `check-code`; the Apple/Lima Harness gate reported `10/10 passed`, and all four
post-handoff host daemons reached Ready through the root-signed activation carrier and far-frame exposure.
The published base digest was
`sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`; the four derived-image digests were
`sha256:c5558991213ee0e6e5aba5f161a3ad4d1d4356582e3d7347f6da87ad6a7d61ec`,
`sha256:fa0f37a5b15a874f018ac72e1a707e16e220ebb2c6bccf24c334760eebf1dde2`,
`sha256:3968f151dc0b59c135afc795d0d1dc99c02c3195a7ec2077a2116b1cdc7d0b66`, and
`sha256:024a9bfaec30e47c81e8cf4f49ce1d2a34c9b1631d3a8f0b6e777c34c2f5c212`.

Dated evidence, 2026-12-03: `trySynchronous` in `Commands.hs` converts a synchronous exception to `Left` and rethrows
`SomeAsyncException`; the WSL2 exposure probe goes through it, and `installedActivationVerificationKeyHex` reads its key file
through `try` at `IOException` only. The `CommandsSpec` case "a synchronous probe failure becomes a refusal and a
cancellation is rethrown" asserts a `userError` yields `Left` and `UserInterrupt` is rethrown; it passed. The key-file
narrowing is by type and has no separate behavioural case.

#### Remaining Work

None.

### Sprint 24.38: Declarative same-run durable readback [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract and one assertion-policy adoption; at most 120 production Haskell
lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`,
`documents/engineering/testing.md`, `documents/operations/demo_runbook.md`

#### Objective

Prove durable state by reading it after an engine-owned settled destroy and fresh invocation of the same
Harness run, without giving project assertion code lifecycle authority.

#### Deliverables

- `durable-readback` declares `AssertAcrossRestart`; the other four cases run only before restart.
- `BeforeRestart` writes the marker through the live Docker/cluster route and verifies the exact
  run-profile durable root in the assertion frame.
- The assertion environment derives the exact profile from the admitted canonical project root and
  retains its provider projection for marker readback and diagnostics in that frame.
- The Harness engine owns intermediate destroy, fresh broker generation, exact snapshot/plan rebind, and the
  second forward; the assertion callback receives only `AfterRestart`.
- `AfterRestart` reads the same marker through the recreated workload and exact durable root, retaining one report row.
- Both configured variants therefore retain exactly five rows and the complete matrix remains exactly 10 rows.

#### Validation

The command-level core fixture proves real protected generation rotation and exact plan rebind; `HarnessSpec`
proves one-row phase merging; `CommandsSpec` fixes the demo policy and phase-specific operations. The live
linux-cpu Harness run must report 10/10 after performing both same-run generations.

On 2026-10-16, the native Linux/NVIDIA matrix reports `8/10 passed`: both variants' durable
readback rows read the absent VM-only alias, while their exact host and node roots contain the marker.
The correction derives the profile root from the admitted generated config, projects it through the
selected provider, and retains the resulting path in the assertion environment for both phases.
`CommandsSpec` adds two behavioral cases for Direct/Lima/Incus, both Windows lanes, Production,
distinct Harness runs, drive separators, and roots containing spaces. All 77 focused cases pass,
as do Fourmolu 0.19.0.1 and HLint 3.10 on both changed files.
The source adoption remains within one production module and the sprint's 120-line budget.

The complete corrected-tree host static gate passes on `matt-caledon-desktop`, native x86_64
Ubuntu 24.04.5 LTS, Linux 7.0.0-38-generic, GHC 9.12.4, Cabal 3.16.1.0, Poetry 1.8.2,
and Python 3.12.3. From `core/`, `cabal build all` and plain `cabal test all` pass, including
2,552/2,552 cases in 231.98 seconds. From `demo/`, `cabal build all` passes in 22.12 seconds;
plain `cabal test all` passes 161/161 demo cases in 2.23 seconds and 2,552/2,552 core cases in
235.92 seconds (240.35 seconds for the workspace command). The exact unfiltered
`cabal test hostbootstrap-demo-test` passes 161/161 in 1.37 seconds (3.72 seconds for the command).
Both provider-live components return their declared no-request `Unsupported` result. The repository
Python code check passes, and `poetry run python -m hostbootstrap.test_all` passes 251/251 in
2.04 seconds. Both edited files retain LF, and `git diff --check` passes. Before/after measurements
over the 29 roots and 862 files agree at
`2270a6319a8e5bc12c64b9edf057f031f79ba673af2677a9cfcf001b3551d11b`.

#### Remaining Work

None. The complete live `linux-cpu` confirmation is owned by Sprint 24.50.

### Sprint 24.39: Non-empty derived-image executable [Done]

**Status**: Done
**Implementation**: `demo/docker/Dockerfile`, `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3); the Dockerfile is the one build call-site adoption
**Sprint budget**: no new named contract; one Dockerfile build/runtime-artifact correction.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/derived_dockerfile.md`,
`documents/engineering/derived_project_standards.md`, `documents/operations/demo_runbook.md`

#### Objective

Make successful derived-image construction prove both the in-image source build and the exported runtime
entrypoint, without depending on BuildKit to snapshot the in-container linked Cabal product.

#### Deliverables

- The final source build uses the same `--ghc-options=-Werror` configuration as the authenticated code-check
  gate that precedes it, so one Docker build tree is not reconfigured under conflicting GHC option sets.
- The Dockerfile binds the exact `cabal list-bin` result and requires the in-image source build to be non-empty.
- The source-built, digest-bound authenticated builder occupies a build-only libexec path. After the web build,
  the Dockerfile copies its bytes with `dd` into a new regular `/usr/local/bin/hostbootstrap-demo` file, removes
  the build-only authority, final-materializes the config, public keys, and web bundle, and requires every
  runtime-critical artifact to be non-empty. The coordinator repeats those checks against the exported image.
- The post-bootstrap `copy-source` continuation re-mints the ephemeral VM-provider witness only after the exact
  share and guest alias have settled, because Incus virtiofs attachment stop/starts the guest and clears `/run`.
- The reference derived-project documentation carries the same warning-clean, final-materialized authenticated
  runtime artifact, config/key/web materialization, and exported-image probe shape.
- The Dockerfile's own comments state that shape in body order: install the coordinator-selected builder and
  the secret-supplied config, run authenticated `check-code`, run the warning-clean Cabal build (checked, not
  shipped), build the web bundle, then materialize the builder bytes, config, public keys, and bundle in the
  final layer. They state that only the build coordinator builds the image, because it supplies the
  `hostbootstrap-builder` named context, the four BuildKit secrets, and the two 64-hex key arguments.

#### Validation

`CommandsSpec` case `the Direct derived build uses only the authenticated BuildKit channel` fixes the
Dockerfile stage order, the final warning-clean build, web build, runtime artifact materialization, and the
exported-image probe. Its coordinator slice runs from `runAuthenticatedDirectImageBuild ::` to
`withAuthenticatedVmBuildSecrets ::`, and its VM needles are bound to the `runVmBootstrap` body. Closure required these cases in `cabal test hostbootstrap-demo-test`, then the complete demo gate:

- a value-level case on a pure exported Direct `docker build` argv function asserting it contains
  `--secret id=hostbootstrap-build-channel,...` and `--build-context hostbootstrap-builder=...`;
- `ignoredBuildEntry ".hostbootstrap" @?= True` (and the same for each other excluded entry), with
  `ignoredBuildEntry` exported;
- the VM call-site needles bound to the pristine-bootstrap VM function body and written so they cannot match a
  definition line (for example `pinnedBase <- resolvePublishedBaseInVM`).

Dated evidence, 2026-08-24: a fresh Production build pulled base digest
`sha256:6254553581475f9f54bd2538d4d5a7ba8528732dabb7c437609014ff56a6aead`, produced derived manifest
`sha256:f5939eb9716a610fbc6e2010392911c2d8eb59df63f6d008bb39e6d0d2730e5b`, and exported a non-empty
80,028,904-byte `/usr/local/bin/hostbootstrap-demo`. The final config (2,579 bytes), both public keys
(32 bytes each), and web bundle (102,333 bytes) were also non-empty before authenticated handoff and the
complete workload sequence succeeded.

On 2026-12-08 the Dockerfile header and key comments were rewritten in body order and name the build coordinator
(build #3) as the only builder, its named context, four BuildKit secrets and two key arguments, both public keys
installed beside `/usr/local/bin/hostbootstrap-demo`, and the one-RUN lifetime of the signed channel and
`hostbootstrap-build-verification` secret. `HostBootstrapDemo.Commands` now exports the pure `directImageBuildArgs`,
which `runAuthenticatedDirectImageBuild` calls, and `ignoredBuildEntry`. The `CommandsSpec` cases "the Direct docker
build argv carries the builder context and every BuildKit secret" and "the staged build context excludes generated, cache
and authority entries and keeps source" assert the `--build-context hostbootstrap-builder=...` pair, each
`--secret id=...,src=...` pair, both key build arguments and the trailing context for the first, and
`ignoredBuildEntry` as `True` for every excluded entry and suffix and `False` for source entries for the second. The
coordinator slice now ends at `withAuthenticatedVmBuildSecrets ::`, and the VM needles are bound to the
`runVmBootstrap` body in forms that cannot match a definition line (`pinnedBase <- resolvePublishedBaseInVM ...`). The
witness-ordering assertion is relabelled "copy-source re-mints the ephemeral provider witness only after the share
settles". `cabal test hostbootstrap-demo-test` from `demo/` passed 283 of 283 under `-Werror`.

#### Remaining Work

None.

### Sprint 24.40: Authenticated reverse-child cluster release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/internal/reverse-executor/HostBootstrap/Teardown/Executor/Internal.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Production modules**: `HostBootstrap.Command.Child`, `HostBootstrap.Command.Child.Reverse`,
`HostBootstrap.Teardown.Executor.Internal` (3; cap 3)
**Sprint budget**: no new named contract and one authenticated reverse-child call-site adoption; at most 120
production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/engineering/testing.md`,
`documents/operations/demo_runbook.md`

#### Objective

Make callback-free reverse work execute its core-owned retained cluster action in the authenticated child frame
and preserve exact Production/Harness profile identity.

#### Deliverables

- The storeless executor delegates callback-free work to one caller-owned core reverse action instead of
  manufacturing a released observation.
- The authenticated child derives `production` or `harness:<run-id>` only from the verified handoff scope and
  uses that exact admitted profile to derive retained cluster ownership.
- `DeleteCluster` releases the exact recorded exposure before the retained cluster; a failed release remains a
  failed teardown observation.
- A callback-free non-core node is terminally foreign-retained because the current frame acquired nothing it can
  release.
- A child frame's core-managed `DeleteCluster` reaches Phase 16's `releaseRetainedCluster` only through
  `runCoreManagedReverse`, and only under the root-signed `Prepared` grant for that operation:
  `runCoreManagedReverse` is reached only from the `Prepared` branch of `runStorelessReversePreparedKernel`.
- The reverse action is a Cabal-private module within the sprint's 120-line budget; no root store, broker,
  signing key, lifecycle authority, or caller-selected cluster identity enters it.

#### Validation

`HandoffSpec` fixes callback delegation, exact profile derivation, exposure-before-cluster order, non-core
classification, and private-module ownership. Its size guards bound the whole lower executor and child reverse
modules at 400 significant lines each, not the sprint's 120-line increment; `core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs` is 62
lines. `ProjectPlanSpec` fixes the third sealed
reverse-cursor use and preserves the existing child owner's two-sprint attribution. The focused gates and the
complete warning-clean core gate must pass. Those are source-text and module-list guards, and until the
`native-reverse` fixture below every `RecursiveLifecycleSpec` step declared `reversedBy`, so
`runCoreManagedReverse` never ran in a test. Closure required that behavioural fixture to exist and pass under
`cabal test all` from `core/`.

Dated evidence, 2026-08-24: the complete core host-static gate passed 2,457/2,457 under `-Werror`; the reverse
child source guard proves the private action is the only core callback, and the live Sprint 24.41 run confirms
its retained-cluster release in four fresh child generations.

On 2026-12-08 the behavioural reverse-child fixture was added to `RecursiveLifecycleSpec`: the fixture variant named
`native-reverse` holds a callback-free core-managed `core:deploy-kind` node and a callback-free `core:deploy-chart` node in
the container frame, and serves its `docker` and `kind` tools from a native `FakeCluster` root. `seedNativeClusterExposure`
records the exact retained cluster, a managed exposure record and the one relay it names under the plan-derived state
directory, as the child frame derives them from its own plan. The cases ran inside the POSIX-row family, so a host
without that row declares them in `CoverageManifest` (now 44 cases, 41 row cases):

- "a routed core-managed cluster delete releases the recorded exposure before the retained cluster" drives a nested
  `destroy` through the authenticated reverse child and asserts the fake's command log shows `relay-delete` before the
  cluster deletion, both the relay list and node list empty afterwards, the kind node `Released`, and the chart node
  `ObservedForeign`.
- "a failed routed exposure release retains the cluster and fails the teardown observation" arms the fake to refuse relay
  removal and asserts the destroy fails with the runtime refusal in the root's diagnostic, no cluster deletion in the
  log, the relay and nodes retained, and the kind node's observation `StepObservedTerminal` (the observation a
  `TeardownFailed` outcome produces). `SubtreeSettled` is a value with no durable record, so its absence is shown by the
  root refusing the next node and reporting the unsettled kind, chart and enclosing nodes.
- "a recorded cluster exposure is re-observed through a local frame child" runs `observeShippedClusterExposureAt` in a
  probe process whose frame child resolves the fixture's fake tools, and asserts the exact recorded host port.

`HandoffSpec` "the reverse lifecycle child is storeless and exact" now also pins that `runCoreManagedReverse` is named
only in `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs` and `core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`, appears exactly twice in the former (import and the one
`driveReverse` argument), and that `driveReverse` reaches `runStorelessReversePreparedKernel` once, inside its
`Right ("prepared", _)` branch. The `RecursiveLifecycleSpec` group passed 46 of 46, the `HandoffSpec` guard passed, and
the production code of this sprint is unchanged.

#### Remaining Work

None.

### Sprint 24.41: Harness recursive-lifecycle acceptance [Done]

**Status**: Done
**Implementation**: no production change; the dated evidence is in this sprint's scope note below
**Production modules**: none (0; cap 3)
**Sprint budget**: no new named contract, no call-site adoption, and zero production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/engineering/testing.md`,
`documents/operations/demo_runbook.md`

#### Objective

Confirm the complete two-variant recursive Harness matrix after every worked-demo capability is present.

#### Deliverables

- Each variant performs pristine recursive Up, all five assertions, settled child-first Destroy, a protected
  fresh same-run generation, recursive Up, durable readback, and terminal close.
- Every pristine generation pulls the published rolling base by repository digest and builds its derived image
  without Docker layer-cache reuse.
- The report is exactly ten rows and the terminal audit finds no provider VM, cluster, workload, generated run
  config, or Harness durable root; the operator-owned test config remains.
- Dated evidence records the gate host, toolchain, duration, run IDs, base digest, and all derived image digests.

#### Validation

Run `hostbootstrap run -- test run all` on a fresh disposable linux-cpu host and require exactly `10/10 passed`.
Then audit the provider and filesystem end state and repeat the core, demo, and Python host-static gates.

#### Remaining Work

None. Completed 2026-08-24 on the disposable `hostbootstrap-phase24-cpu-host` gate host: Ubuntu 24.04.4 LTS,
Linux 6.8.0-138-generic x86_64, Incus 6.0.0, Docker 29.1.3, Python 3.12.3, GHC 9.12.4, Cabal 3.16.1.0, and
`hostbootstrap` 0.1.0. The fresh Harness command completed in 105m12.680s and reported exactly `10/10 passed`.
Both `hello-world` (`run-6d81c1594f58`) and `hello-universe` (`run-7059dc5c98eb`) performed write → settled
Destroy → fresh Up → read within one run.

Every one of the four pristine generations pulled published base digest
`sha256:6254553581475f9f54bd2538d4d5a7ba8528732dabb7c437609014ff56a6aead`; their derived image digests were
`sha256:d2c003d48ca746e60d9ca96fb20422dca2b65184e09c33f8660c1c81e3df238e`,
`sha256:c3d185248323121a63b937ae2122020b469eecf824e225035d49bcbe1719d98f`,
`sha256:72a2064bc698e59832dd0f5f4792323d36dc4b5e3fbecf8539dd3b161cdfe7b0`, and
`sha256:c274ee1ecb7898acccc74eb7e5ab8b89432eaf9e6b126379c9722ed735dac615`. The terminal audit found no
`hostbootstrap-demo-vm`, no Harness `.test_data`, and no generated `hostbootstrap-demo.dhall`; the
operator-owned `hostbootstrap-demo.test.dhall` remained. The post-run gates passed core 2,457/2,457, demo
145/145, Python 231/231, and Python coverage 1,331/1,331 statements.

### Sprint 24.42: The live demo matrix run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the dated live demo lifecycle and matrix run inside the universal linux-cpu realization.

The claim this sprint makes is about the universal floor, whichever outer host realizes it. Where that
host is Windows, the additional Windows-only wall, ownership, and accelerator behavior the same run
exercises is owned by the
[Windows and WSL2 substrate phase](phase-28-windows-and-wsl2-substrate.md), not asserted here.

#### Deliverables

- one dated run of `hostbootstrap run -- project up`, `project down`, `project destroy`, and
  `test run all` reporting `10/10 passed`, naming its host.

#### Validation

The gate host is native x86_64 Windows 11 Home 10.0.26200 with an AMD Ryzen 7 5700G, 15.87 GiB of
host memory, and an NVIDIA GeForce RTX 3090 on driver 616.64. Its toolchain is GHC 9.12.4,
Cabal 3.16.1.0, Poetry 2.4.1, repository-venv Python 3.14.7, Docker CLI 29.6.1, and WSL 2.7.10.0 on
kernel 6.18.33.2-2. The universal `linux-cpu` realization is the WSL2 Linux guest the provider owns.

The current-source static preflight passes on that host. From `core/`,
`cabal test all --ghc-options=-Werror` passes 2,500/2,500 in 329.88 seconds, and the provider-live
component reports its declared no-request `Unsupported` outcome. From `demo/`,
`cabal build all --ghc-options=-Werror` is warning-clean and
`cabal test hostbootstrap-demo-test --ghc-options=-Werror` passes 149/149 in 5.40 seconds. From the
repository root, `poetry run python -m hostbootstrap.check_code` passes and
`poetry run python -m hostbootstrap.test_all` passes 235/235. The 46-file covered source measures
`bead951148f4b26e04c53272877c55c4f80539619efd081335bdeea7367846dd`.

The fresh Production sequence runs through the repository Python bootstrapper against that same
covered source. The generated config declares 6 CPUs, 10 GiB memory, and 80 GiB storage and measures
SHA-256 `5ec0092759c6818db0879c97399f5f33f345062781adf06d5e8214378fbb0a22`. The three canonical
commands are `poetry run hostbootstrap run --project-root demo project up`, `project down`, and
`project destroy`; each uses the harness-owned durable Windows launcher.

| Command | Result | Duration |
|---------|--------|----------|
| Up | exit 0 | 3,542.59 s |
| Down | exit 0 | 33.30 s |
| Destroy | exit 0 | 12.61 s |

Up builds the native project inside a fresh Ubuntu 24.04.4 WSL guest, pulls published CPU/amd64 base
digest `sha256:e46fb5699af246dc631704cd9bba5020776a7e96fbba1f4c450b5b9971ffb9d5`, and builds derived
image `sha256:866175c5db3841f4019f19e82e7d183be57e6f3f3f556950dcc2eda9fc835122`. The in-image quality
gate and the exported runtime, config, key, and web checks pass. The kind control plane and the exact
exposure relay run; web, MinIO, and registry pods are Ready and their health endpoints return HTTP 200.
The budget endpoint reports 6/10/80 and `Hello, world!`, the durable endpoint reads the preserved
marker, and the Windows accelerator returns 5 for 2 + 3 with backend `windows-gpu` and artifact hash
`fc76cd884d2539b8`. Down stops the daemon and utility VM and restores the original wall bytes; an
explicit cold guest restart observes the same alias device/inode, target, ownership record, and durable
marker. Destroy removes the distribution, Production mode, and alias ownership row, closes the lease at
epoch 8, and leaves the reverse intent terminal at version 6.

The complete Harness matrix then runs against the same covered source. The harness `test init` entry
writes `.build/hostbootstrap-demo.test.dhall`, which declares the same 6/10/80 resources and the two
stable variants and measures SHA-256
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`. The repository Python
bootstrapper's complete-matrix entry, launched through the harness-owned durable Windows launcher,
starts at 2026-09-11 01:28:44 UTC, exits 0 at 04:26:15 UTC after 10,651 seconds (2 hours 57 minutes
31 seconds), and reports exactly `10/10 passed`. Both `hello-world` (`run-7a1188be2e68`) and
`hello-universe` (`run-7eeb3f4ea634`) pass pristine bootstrap, web build, end-to-end tabs, registry
persistence, and durable readback; each durable-readback case crosses settled destruction and fresh
same-run cluster recreation before reading its retained bytes.

The matrix performs four pristine generations, one per fresh WSL2 guest, at global wall fences 23, 24,
25, and 26. Every generation installs a fresh Ubuntu 24.04 distribution, pulls published CPU/amd64 base
digest `sha256:e46fb5699af246dc631704cd9bba5020776a7e96fbba1f4c450b5b9971ffb9d5` without Docker
layer-cache reuse, and builds its own derived image:

| Variant | Generation | Derived image digest |
|---------|------------|----------------------|
| `hello-world` | 1 | `sha256:8997e96ad7e45b71d888b1d51b80227c6e79540cac96ebb4a474cfcac851032d` |
| `hello-world` | 2 | `sha256:de2d2bcfa28c033d6f0d46339021cb6e7181a04f82ca153f9a2ca55b79648a8b` |
| `hello-universe` | 1 | `sha256:0c872c258e4cc260e87219bcb0fb00b163e5bfc6218956087d9c5f1414da685a` |
| `hello-universe` | 2 | `sha256:9e388ac4f0c17d23393824b6db4886bde36f300f3914a76cd706305e9e3f33d8` |

The terminal audit finds both leases `closed`, at epochs 4 and 8, and both profiles `available`. No
project mode, generated-config, or data-root record remains. The generated
`.build/hostbootstrap-demo.dhall` is gone while the operator-owned
`.build/hostbootstrap-demo.test.dhall` remains at its exact hash; `.test_data` exists and is empty and
neither run data directory survives. No WSL distribution is installed, the utility VM is stopped, and no
demo daemon or detached matrix process runs. The global wall is released and `.wslconfig` holds its exact
original SHA-256 `2986099d4e292abed1bacbf7b7cb514188bad4304f930800803a85470ee4e694`. The terminal 46-file
source measurement still matches the in-run
`bead951148f4b26e04c53272877c55c4f80539619efd081335bdeea7367846dd`.

#### Remaining Work

None. The dated run above is complete: the Production sequence, the `10/10` matrix, the terminal
ownership audit, and the matching source measurement.

### Sprint 24.43: The demo's daemon claims are protected-store entries [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
`core/hostbootstrap-core/test/EffectSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`, `documents/architecture/ownership_invariant.md`

#### Objective

Hold the host accelerator daemon's lifecycle operation and ownership claim as protected-store entries, so a
hard kill of `project up` at any point, including between the ownership claim and the pid write, leaves state
the next run resolves without an operator deleting records by hand.

#### Deliverables

- The lifecycle operation is `withProtectedEntry` over a store in the daemon's own directory: an OS-released
  exclusive lock spanning the whole bracket, so a dead holder of the operation is released by the kernel.
- The ownership claim outlives the process, so it is a compare-and-swapped protected record written under that
  operation entry (`claimHostAcceleratorDaemon`), with `ExpectAbsent` refusing a second live holder and
  `hostAcceleratorDaemonOwned` answering the pid/ownership consistency check.
- One function taking the suffix (`hostAcceleratorDaemonPath`) replaces per-file path accessors.
- A stale claim from a killed predecessor is resolved by the next run: an owner record with no pid file, or an
  empty one, left by a hard kill between the claim and the pid write, is released when no process with the
  daemon's identity runs, and the POSIX pid file is written atomically (temporary file plus rename).
- The stop sequence is a pure decision over (pid file present, owner present, pid, graceful exit, identity
  still ours) interpreted by a thin IO shell: it never signals a PID whose identity probe does not match, and
  preserves the pid file when the process survives a forced stop.
- The Windows launch, stop, and identity-probe PowerShell text quotes through the core `powerShellQuoteArg`;
  the demo carries no quoter of its own, and the Windows launch's argument list is rendered from
  `hostAcceleratorDaemonArgs`, the argv the identity matcher reads.

#### Validation

The host static gate. Closure requires these cases in `cabal test hostbootstrap-demo-test`, then the complete
demo gate:

- a `CommandsSpec` decision table over the pure stop decision: pid absent and owner absent gives no action;
  owner present and pid absent with no matching process gives release; owner present with an empty pid file
  gives release when no matching process runs; a dead or reused PID (identity `Right False`) gives remove-pid
  without signal; a survivor of the forced stop gives refuse-and-preserve-pid; pid present with no owner
  gives refuse;
- a `CommandsSpec` Windows identity row with a matching command line and a different `ExecutablePath`
  (`C:\other\impostor.exe`) expecting `False`, and a row with only one output line expecting `False`;
- a `CommandsSpec` case that the Windows launch script carries every element of `hostAcceleratorDaemonArgs`
  quoted by `powerShellQuoteArg`;
- an `EffectSpec` source guard that fails on any top-level PowerShell quoter definition outside the core quote
  module, under any name, with powerShellQuote listed in `retiredQuoterSpellings`.

The behavioural kill-and-restart confirmation belongs to the acceptance phase that declares the hardware: the
daemon runs only on Apple Silicon and Windows/GPU, so no `linux-cpu` gate reaches it. On Apple Silicon it is
[Phase 26](phase-26-apple-silicon-substrate.md) Sprint 26.8, which kills the daemon and its launcher at two
points; the window between `claimHostAcceleratorDaemon` and the pid-file write cannot be hit from outside the
process, so it stays covered by this sprint's `CommandsSpec` decision table. Dated evidence: the
protected operation and claim records landed with `CommandsSpec` pinning their construction, and the demo suite
passed 151/151.

**2026-12-08 — stop decision, atomic pid, and core quoter landed.** `demo/src/HostBootstrapDemo/Commands.hs`
now takes the stop sequence from the pure `hostDaemonStopStep` over `HostDaemonStopFacts` (pid file absent,
empty, or recorded; owner present; graceful exit; identity still ours; forced exit; unrecorded process found)
with `stopHostAcceleratorDaemonUnlocked` as the thin observing shell. An owner record with an absent or empty pid
file is released after `hostDaemonIdentityScan` finds no process with the daemon's identity, and refused when one
runs; the POSIX pid file is written by `writeHostAcceleratorDaemonPidAtomic` (temporary file, then rename). The
private powerShellQuote is deleted: `hostAcceleratorDaemonPowerShellScript` quotes through `powerShellQuoteArg`
and renders its `-ArgumentList` from `hostAcceleratorDaemonArgs`. `cabal test hostbootstrap-demo-test` passed
285/285, including the new `CommandsSpec` cases `the host daemon stop decision table`, `no step of the stop
decision signals before the identity probe matches`, `the POSIX identity scan matches only the daemon's own
command`, the two Windows identity rows (impostor `ExecutablePath`, one output line), and the argv-quoting
assertions added to `the Windows host daemon launches hidden and tracks its pid`. In
`core/hostbootstrap-core/test/EffectSpec.hs`, powerShellQuote joined `retiredQuoterSpellings`, the retired-name
guard now also reads `demo/src`, and a shape guard fails on a `"'" ++ concatMap` quoter under any name outside
`core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs`; the focused `EffectSpec` group passed
56/56.

#### Remaining Work

None.

### Sprint 24.44: The demo's cluster configuration and tool paths are its own [Done]

**Status**: Done
**Implementation**: `demo/kind.yaml`, `demo/nvkind-in-cluster.yaml`, `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/test/CommandsSpec.hs`, `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostTool.hs`,
`core/hostbootstrap-core/test/HostToolSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/derived_project_standards.md`

#### Objective

The selector branches once per cluster template that differs, and each checked-in template names the Haskell
renderer as the authority for its bytes. The base image's style-tool location stays a constant the Python
bootstrapper owns and passes as a build argument. The demo's code-check resolves `fourmolu`, `hlint`, and
`cabal` through the closed core `HostTool` resolver and invokes each by the absolute path it admits, on a host
as in the image, so no ambient `PATH` lookup of its own stands outside the § K boundary.

#### Deliverables

- The selector branches once per configuration that differs, or the configurations are made to differ for the reason the branch claims.
- The drift guard that counts mount lines in those files is updated with them.
- The style-tool location reaches the demo through the configuration seam rather than as a literal.
- The demo's code-check resolves its tools on a host as well as in the image through `HostTool.discover`: the
  enumeration names `Fourmolu`, `Hlint`, and `Cabal`, the external tools the check drives, and
  `HostBootstrapDemo.Commands` calls no `findExecutable`. A tool the resolver does not admit refuses by name
  before any check runs. Its Haddock claims no version pin the base image does not hold.
- Each checked-in template's header names the Haskell renderer (`HostBootstrapDemo.ClusterConfig.renderYaml`)
  as the authority for the bytes the plan-owned path applies, calls the file a reference copy that
  Sprint 24.34's byte-agreement case holds equal, and scopes its lanes exactly: `kind.yaml` serves the Kind
  lanes (Linux CPU in-cluster and the Apple/Windows host-resident accelerator); the Linux GPU lane uses
  `nvkind-in-cluster.yaml`.

#### Validation

The host static gate, plus this phase's demo suite. The tree holds `kind.yaml` and `nvkind-in-cluster.yaml`;
the selector branches twice, once per template that differs, and the selector case asserts that the
in-cluster and host-resident contexts choose the same template. `HASKELL_STYLE_TOOLS_DIR` stays owned by the
Python bootstrapper, which passes it as a build argument and the base image puts on `PATH`. Dated evidence:
the demo suite passed 151/151.

Closure also requires: `HostToolSpec` cases that `toolCommandName` of `Fourmolu`, `Hlint`, and `Cabal` is
`fourmolu`, `hlint`, and `cabal`, and that the enumeration's membership pin lists them; a `CommandsSpec` case
over a pure resolution step showing that an unresolved tool refuses with `check-code: <tool> is not available`
before any check runs; and a scoped `CommandsSpec` guard that `demoCheckCode` and its helpers name no
`findExecutable`. All pass under `cabal test all` from `core/` and `cabal test hostbootstrap-demo-test` from
`demo/`, followed by both host-static gates.

Dated evidence, 2026-12-04: `HostTool` names `Fourmolu`, `Hlint` and `Cabal` with their command names (pinned in `HostToolSpec`'s
membership list and a canonical-name case), `demoCheckCode` resolves each through `HostTool.discover` and the pure
`admitCheckTool` step, which refuses an absent tool with `check-code: <tool> is not available` before any check runs, and
`Commands.hs` no longer imports `findExecutable`. The `CommandsSpec` case asserts the refusals and that the `demoCheckCode`
slice names no `findExecutable`. The `HostToolSpec` group and the demo suite (184 of 184) passed. The template headers and the
`demoCheckCode` Haddock were corrected on 2026-12-03.

#### Remaining Work

None.

### Sprint 24.45: The worked-demo gate against the current tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Record the complete worked-demo gate against the current covered tree. The host realizes the universal
`linux-cpu` baseline through its supported provider; a Direct Linux GPU run exercises a different lane.

#### Deliverables

- The declared gate runs in full: both demo Cabal legs, the core host-static gate, and the live
  `project up`, `project down`, `project destroy` and `test run all` legs.
- A gate-evidence row records the gate host, the commands as run, and the case total.
- The covers digest is re-measured over this phase's own paths and recorded.

#### Validation

The phase's own gate. It brings up real provider, Docker and cluster state on the host that runs it.

The gate ran in full on 2026-09-14 inside a `linux-cpu` guest VM on an NVIDIA Linux host, described below.
Its recorded source digest precedes the lifecycle short-close correction; the 2026-09-17 run on
`matt-junction` recorded at the end of this section covers the corrected tree.

The `linux-cpu` gate host is a guest VM, because this machine reports `/dev/nvidiactl` and
`/proc/driver/nvidia/version` and therefore realizes `linux-gpu` on metal. The guest was created with no
provider installed, so the chain's own `ensure` step installed Incus inside it — which is what exposed
the two repairs this run also confirms.

The Production sequence:

| Command | Result | Duration |
|---------|--------|----------|
| `project init` | exit 0 | 1,012.69 s |
| `project up` | exit 0 | 2,527.69 s |
| `project down` | exit 0 | 18.56 s |
| `project destroy` | exit 0 | 31.88 s |

`project init` writes the sibling config, which measures SHA-256
`b949ceb3c943ec9b04206b4cbdd2fcf8d2a80da03236745450556c60ae2dcae1`; its duration is the cold host-native
build of the project binary inside the guest, not the command's own work. Up provisions the Incus guest,
builds the binary there, pulls published CPU/amd64 base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, and builds derived image
`sha256:37c013915c0999fa055fcdf055ef649cbb309f2c7462869d398947363ad4ebab` before descending into it for
the cluster, registry, workload and web service. Down stops the guest through its retained ownership
record. Destroy then reports
`project destroy: starting hostbootstrap-demo-vm so its retained children can be reached`, unwinds every
retained child through the frame it reopened, and deletes the guest — the observable the reachability
repair exists to produce, and the exact point at which the same sequence failed before it.

The complete Harness matrix then ran against the same covered source, from 18:34:50Z to 21:14:25Z:
exit 0 after 9,574.61 seconds (2 hours 39 minutes 35 seconds), reporting exactly `10/10 passed`. Both
`hello-world` (`run-3546b7b4d7f`) and `hello-universe` (`run-7bade736622`) passed pristine bootstrap, web
build, end-to-end tabs, registry persistence, and durable readback; each durable-readback case crossed a
settled destruction and a fresh same-run recreation before reading its retained bytes. The four pristine
generations each built their own derived image:

| Variant | Generation | Derived image digest |
|---------|------------|----------------------|
| `hello-world` | 1 | `sha256:34e7966ebf4e6a47d0ca4d414b1e72cce3eba586160e74ac911542c973963e1f` |
| `hello-world` | 2 | `sha256:cd97972a87414af4b26234083e5b368b4c948d8239afb3866042e6c4d0a2c042` |
| `hello-universe` | 1 | `sha256:14f6bdab08eba4ac8085b689ce46ccd897f2d897f02218afd272b58c4f8ebca2` |
| `hello-universe` | 2 | `sha256:7118d37280fb8ff373c21201bea52c545d77ee11d936919b89f586f43c841eaf` |

The terminal audit is clean: `incus list` reports no instance, the generated
`.build/hostbootstrap-demo.dhall` is gone while the operator-owned
`.build/hostbootstrap-demo.test.dhall` remains at
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`, and `.test_data` exists and is empty.
`kind` and `docker` are absent from the gate host's own `PATH`, which is correct for this lane: both live
inside the guest the run created and deleted.

On 2026-09-16, the complete native Windows static gate passes against the short-close correction:
`cabal build all` and `cabal test all` from `core/` (2,543/2,543), `cabal build all`,
`cabal test hostbootstrap-demo-test` (151/151), and `cabal test all` from `demo/`
(151/151 plus 2,543/2,543 core cases), plus the repository Python code check and 251/251
Python tests. The host and command options are recorded in Sprint 17.57. The post-closure documentation
validator passes 11/11 in 6.19 seconds. Production initialization through the repository Python
bootstrapper and harness-owned durable Windows launcher succeeds at 20:33:23 UTC in 27.64 seconds.
Its generated Production config measures SHA-256
`5ec0092759c6818db0879c97399f5f33f345062781adf06d5e8214378fbb0a22` and declares 6 CPUs,
10 GiB memory, and 80 GiB storage. The independently provisioned Linux host also passes every static
gate leg and is removed before Production bring-up begins.
The same durable launcher runs the repository Python bootstrapper's complete Production sequence:

| Command | Result | Duration |
|---------|--------|----------|
| `project up` | exit 0 | 2,618.06 s |
| `project down` | exit 0 | 15.38 s |
| `project destroy` | exit 0 | 9.82 s |

Up runs from 20:39:44 UTC to 21:23:22 UTC. It creates a fresh WSL2 guest at wall fence 31, pulls
published CPU/amd64 base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, and builds image
`sha256:11755765a487337268d3fa68d63fc48711672570b96f2c531507bddda6e4a3ef`.
The image quality gate, web build, exported-runtime verification, unmodified Kind import, registry
push, and web exposure pass. The hidden native Windows accelerator daemon becomes ready at a
loopback-only endpoint. Down restores the original wall before stopping the guest; destroy removes
the stopped guest and exits at 21:23:47 UTC.

The terminal Production lease is `closed` at epoch 11 and no project mode remains. The daemon and WSL
distribution are absent, no active wall record remains, and the original `.wslconfig` hash is restored.
The operator test config retains its exact hash. Production durable data remains, as `destroy` intends.
The runbook's disposable Production-config removal is performed only after its original hash is checked;
the idle WSL utility VM is then shut down before the complete Harness matrix begins.
The complete matrix starts at 21:26:26 UTC with `hello-world` run `run-6e2eb13b6da4`, wall fence 32.
It exits 1 at 22:08:19 UTC after 2,512.69 seconds with `0/12 passed`: an invalid tar header during
Kind image extraction causes failed bring-up, and the corrected close check preserves the unresolved
run instead of releasing its mode. Sprint 28.5 records the image, layer, retained lease, and wall audit.

The final session-journal and canonical-resource corrections pass the complete Windows static gate:
core 2,547/2,547, demo 151/151 plus 2,547/2,547 core cases, Python code
checks, and 251/251 Python cases. The independent x86_64 Linux gate also passes: 2,552 core cases,
151 demo cases, both Python legs, and the complete demo workspace. The focused demo gate passes
all 151 cases on both platforms. The 46 covered
files now measure `281a2cd1e6247562ae90d3edb1738daa0b498b6c9072c6a382b296ab31e63f5c`.
The normal harness recovery retry at 23:01:51 UTC closes the abandoned session but retains its
unsettled canonical provider/share ownership and Harness mode. It exits 1 with `0/10 passed`, all
refused, after 26.52 seconds. That retained mode also excludes a fresh Production cycle. No complete
current-source live gate is claimed; the previous Production pass predates these corrections.

On 2026-09-17 UTC, the native Linux visit validates the settled working tree on `matt-junction`
and its existing `hb-linux-cpu` gate VM. All 976 tracked working-tree files are copied and verified
byte-for-byte before the live gate. The native host passes `cabal build all` from `core/` and `demo/`,
the focused demo suite (151/151), and the complete host static gate after the real-kernel replacement
fixture corrections in phases 14 and 19: core `cabal test all` passes 2,552/2,552 in 176.58 seconds;
the demo workspace passes 2,552/2,552 core cases in 175.82 seconds plus 151/151 demo cases in
0.69 seconds; the repository Python code check and 251/251 Python tests in 1.65 seconds pass.
The VM reports `substrate: linux-cpu (amd64)` and begins with an empty nested provider inventory
and test-data root. Repository Python-bootstrapper `project init` succeeds.

Production `project up` passes, observed complete by 01:28:28 UTC. It pulls CPU/amd64 base
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, builds image
`sha256:2eb9674f9485106b38afdc36b75f1d987fa2d8e349e2b758f4e94930796dca30`, passes the image quality
gate, web build, exported-runtime verification, unmodified Kind import, and registry push, and reaches
Running web and accelerator pods. `project down` exits 0 in 9.454 seconds. `project destroy` restarts
the stopped guest to reach its retained children, exits 0 in 34.250 seconds, and leaves the nested
Incus inventory empty. The Production lease is `closed` at generation 14, project mode is absent,
and Production durable data is retained. The generated Production config measures
`b949ceb3c943ec9b04206b4cbdd2fcf8d2a80da03236745450556c60ae2dcae1`; the operator test config
retains `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
The disposable Production config is removed only after that check. `test init` refuses to overwrite
the existing operator test config, which is retained unchanged.

The complete `test run all` starts at 01:30:37 UTC and exits 0 with `test report: 10/10 passed`
in 9,408.679 seconds (2 hours 36 minutes 48.679 seconds). Both variants pass `pristine-bootstrap`,
`web-build`, `e2e-tabs`, `registry-persistence`, and `durable-readback`, including destruction and
same-run recreation before durable readback. Each of the four generations passes exported-runtime
verification and the unmodified Kind import:

| Variant and run | Generation | Derived image digest |
|-----------------|------------|----------------------|
| `hello-world`, `run-270210cc9b7` | 1 | `sha256:414335c49d125bbb5417719240dfe482ec326fa707dd642cf192f205e4eda755` |
| `hello-world`, `run-270210cc9b7` | 2 | `sha256:cfb80494a89ac1c564ac0841c460d2c485e88eb6bfac9229282a8f4b6083faa5` |
| `hello-universe`, `run-6bd796f49d0` | 1 | `sha256:5260f0334c222cdc3640e8d98b2fd52bc125d74f43ae3a1e5181d157c41a3797` |
| `hello-universe`, `run-6bd796f49d0` | 2 | `sha256:53fd80771c56155ef65d1df98849d88c9bc31aa566aeb745e79a6cbb490cdb59` |

The terminal audit at 04:10:38 UTC finds no nested Incus instance, both current Harness leases
`closed` at generations 18 and 22, both profiles `available`, and no mode, generated-config ownership,
or data-root ownership record. The generated config is absent, `.test_data` is empty, and the operator
test config retains its exact hash. The 46 covered files remeasure to that dated run's original digest.
The current-source baseline gate is complete; the preserved Windows run remains owned by phase 28.
The post-closure `DocValidatorSpec` check passes 11/11 in 2.66 seconds.

#### Remaining Work

None.

### Sprint 24.46: The consumer's provider opens on every lane it stops [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrap.Command` (2; cap 3)
**Sprint budget**: the reachability and stop branches of an action this consumer already receives; at most
120 production Haskell lines and no new type.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

The recursive lifecycle command's reachability step asks the provider reverse to reopen an existing
managed frame so retained children can settle. A reverse opens only a provider the run reached and
retained; a provider that was never created admits no guest descent, guest cleanup, or provisioning.

#### Deliverables

- The Incus branch opens through the retained ownership record, with no caller-supplied generation or
  owner, exactly as its stop and delete peers do.
- The Lima branch admits a present instance of the managed name before using the plan's reboot-ready effects
  and the forward path's readiness probe.
- WSL2 settles the wall in the prepared root reachability call before starting the distribution, so a destroy
  descent after `project down` runs inside the project's cordon.
- The non-Incus stop branch observes its outcome: after the stop effects it probes the running state and
  returns `TeardownFailed` when the frame still runs, rather than reporting `TeardownReleased` unobserved.
- A failed forward before provider creation performs no guest descent or guest cleanup, and the Harness lease
  and mode of that run reach a terminal state.
- Neither branch can reach the stop effect while answering a reachability step.

#### Validation

The worked demo's own live gate on the Incus lane, where the observable is `project destroy` reporting
that it started the provider and then settling every retained child. Every recorded Incus-lane run
(2026-09-14, 2026-09-17, 2026-09-30) predates the 2026-10-20 admission probe that now runs before the
Incus branch, so the Incus-lane confirmation of the current tree is owed. The Lima and WSL2 branches are
confirmed by the [Apple Silicon](phase-26-apple-silicon-substrate.md) and
[Windows and WSL2](phase-28-windows-and-wsl2-substrate.md) acceptances, each on its own hardware; this
phase does not claim them.

**2026-10-17 — absent-provider refusal exposes open work.** The standalone native Apple
matrix refuses its unchanged 80-GiB storage budget against 29 GiB free before forward provider
creation. Reverse then starts an absent `hostbootstrap-demo-vm`, provisioning a default
4-CPU/4-GiB/100-GiB guest rather than reopening retained work. Guest child admission and alias
cleanup fail because that guest has no installed project binary or durable alias. The matrix
reports `0/12 passed`, with unresolved teardown and mode closure. The gate-created guest is
stopped and deleted after its ownership and lack of project state are independently established;
the bound Harness lease and mode are preserved. Sprint 26.7 records the exact failed run.

No dated entry records a selected `test run` between that attempt and the 2026-10-20 visit, or how the
retained `run-3096b80fd8548` lease, its Harness mode, and its consumed profile leave the protected store: the
2026-10-20 visit (Sprint 24.50) begins with `.hostbootstrap` absent. This phase therefore claims no
confirmation that a later run recovers a capacity-refused, Bound Harness lease and its mode; the
2026-12-10 live refusal runs below record what the current tree leaves behind.

**2026-10-20 — admission and native validation pass.** Reachability probes provider
existence before either provider branch. The pure admission decision returns `TeardownFailed` for
an absent frame, keeping unobserved children outstanding without provisioning or entering a guest.
`CommandsSpec` covers both decision values and guards their call-site order; `TeardownSpec` applies
the real forest transition to the failed reachability observation and verifies retained child work
with no guest descent.

On `MacBookPro`, native arm64 macOS 26.6.2, GHC 9.12.4 and Cabal 3.16.1.0,
`cabal build all` from `core/` and `cabal build all -j1` from `demo/` pass. Plain
`cabal test all` passes in both workspaces: 2,553/2,553 core cases in 553.83 seconds from
`core/`, then 2,553/2,553 in 552.81 seconds plus 164/164 demo cases in 6.25 seconds from
`demo/`. The separately declared `cabal test hostbootstrap-demo-test --test-show-details=direct
--test-options=--hide-successes` passes 164/164 in 5.86 seconds. Both provider-live components
report their declared not-requested `Unsupported` result. Repository-root
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
pass; the final Python runner reports 251/251 in 2.45 seconds. Fourmolu 0.19.0.1 and 0.21
and HLint 3.10 accept all three changed Haskell files.

The additional native negative probe uses `cabal repl exe:hostbootstrap-demo
--repl-options=-ignore-dot-ghci` from `demo/`, real substrate detection and `buildHostConfig`,
and the normal Production-default `projectConfigForRole`. Calling
`demoProviderReverse pc cfg ReachFrame` returns the exact absent-frame `TeardownFailed`;
the equality assertion passes and GHCi exits 0 at 16:35 UTC. Independent snapshots at
16:34:47 and 16:35:36 UTC, with a half-second Lima/state monitor between them, observe
no VM and unchanged absence of `.build`, `.hostbootstrap`, `.data`, `.test_data`, identities,
and daemon state. This proves the actual absent-Lima callback without allocating a failed
Harness lease; it does not claim full capacity-refusal recovery or a traced guest-command count.

Closure requires, beyond the cases above: a `CommandsSpec` case over a pure WSL2 reachability plan asserting
the wall effects and cordon reconcile precede the reboot-start effects, matching `runVmUp`'s
existing-instance order; a `CommandsSpec` case over a pure stop-outcome decision returning `TeardownFailed`
when the post-stop running probe still observes the frame and `TeardownReleased` only when it does not; the
`CommandsSpec` existence-probe decision rows under Remaining Work; the complete demo gate; and the two live
runs below, each recorded here with its host, date, and terminal state.

**2026-12-08 — reachability cordon, observed stop, and no-distribution probe landed; live runs still owed.**
In `demo/src/HostBootstrapDemo/Commands.hs`, `demoProviderReverse`'s `ReachFrame` branch now runs
the existing-frame effect plan: on WSL2 the wall effects of `planProviderProvision`, then
the cordon reconcile, then the start effects. The non-Incus stop branch observes the outcome through `providerFrameRunning` (WSL2's
running-member probe, Lima's `statusVMArgs` listing) and `demoProviderStopOutcome` returns `TeardownFailed` when the
frame still runs. `substrateExists` decides through the pure `providerExistenceDecision`, which maps a non-zero exit
that `wslReportsNoInstalledDistributions` recognises to absent and keeps every other non-zero exit a refusal.
`cabal test hostbootstrap-demo-test` passed 289/289, including the new `CommandsSpec` cases “WSL2 reachability
re-acquires the wall and cordon before it starts the distribution”, `Lima reachability starts the instance with no
wall or cordon`, `a provider stop is released only when the post-stop probe sees the frame stopped`, and `the
provider existence probe reports an absent distribution on a host with no distribution`. The two live runs below
were not run in that session, so the sprint stayed Active until the 2026-12-16 sequence below.

**2026-12-10 — refusal before acquisition run live; two close defects repaired.** Host: x86_64 Ubuntu 24.04
desktop, Linux 7.0.0-44-generic, NVIDIA RTX 3090, GHC 9.12.4. This host classifies as `linux-gpu`, so the demo
takes the direct lane; the Incus branch is not exercised by this run. With 40 GiB free against the declared
80 GiB, `poetry run hostbootstrap run --project-root demo test init`, then `... test run all`, on the unrepaired
tree reported `0/12 passed`: `teardown` was `LEAKED?` (the reverse tried `docker run` of the never-built
`hostbootstrap-demo:local`), `mode close` was `broker generation 2 does not match the recorded generation 1`,
and `hello-universe` was refused. The store held the lease and the Harness mode at generation 2 and no
`effect.` or `resource.` record. Two causes:

- `withExactHarnessDestroyGeneration` rotated the mode and bound lease onto a fresh generation but left the
  `OwnedHarnessCloseControl` holding the source tuple, so any reverse short of settlement closed under a
  superseded generation. The kernel now rearms the control with the rotated tuple before the reverse; no epoch
  or ownership check changed.
- The metal-host budget preflight ended the step with `die`, so the command could not take its existing
  true-pre-effect refusal route. `preflightDemoLifecycleHost` now raises `SafetyRefusal`.

The `CLISpec` case `a pre-effect bring-up failure whose reverse stays unsettled closes its rotated generation`
fails before the core repair (one forward call of two) and passes after it. The `CommandsSpec` case `the host
budget preflight refuses before acquisition instead of failing the lifecycle` covers the demo repair. The
Harness, authority, and CLI core cases passed 694/694 and `cabal test hostbootstrap-demo-test` passed 345/345.
The live re-run on the repaired tree reported `0/10 passed`, every row `REFUSED` with the capacity reason, with
no `teardown` or `mode close` row and both variants admitted. Its recovery sweep closed the first run's retained
lease; afterwards all three leases read `closed`, no Harness mode record remained, and the generated config
and data generations were absent. `incus list`, `docker ps -a`, the Docker image list, `kind get clusters`,
and the `DOCKER-USER` chain were identical before and after. The live runs exercise the refusal route; the
rearmed unsettled-reverse route is covered by the `CLISpec` case only.

**2026-12-10 — refusal before provider creation run live on `linux-cpu`.** Host: the dedicated Incus VM
`hostbootstrap-phase15-cpu-20261205` (Ubuntu 24.04, 6 vCPU, GHC 9.12.4) on the desktop above; the bootstrapper's
`doctor` classifies it `linux-cpu`. The guest copy matched every tracked and untracked source file of the host tree
(four plan documents differed). Poetry 2.5.3 was installed into a guest-only venv, and the runs took the real route:
`poetry run hostbootstrap run --project-root demo test init`, then `... test run all`, with the 80 GiB storage
budget unchanged. Both `test run all` runs reported `0/10 passed`, every row `REFUSED`, with no `teardown` or
`mode close` row and both variants admitted. At the guest's configured 12 GiB the reason was memory (`wants 10 GiB +
4 GiB host reserve, host has 10 GiB`), which preempts the storage check. The guest was then raised to 16 GiB for a
second run, which gave `storage wants 80 GiB, host has 45 GiB`, and restored to 12 GiB afterwards. All four leases
read `closed`, all four profiles `consumed`, and the store held no mode, resource, or effect record; the generated
run config was absent and `.test_data` was empty. Before and after the runs, `incus list --all-projects` and
`docker ps -a` were empty, `kind get clusters` found none, and the Docker images, volumes, and networks were
unchanged. No provider instance existed to take a guest command; commands were not traced. One cached Incus image
changed fingerprint, which `incus image info` attributes to the daemon's auto-update at guest start (uploaded 12:06
UTC, last used 2026-12-08). The guest retains the built demo, its closed protected store, and the venv.

2026-12-14, linux-cpu guest: the first Production `project up` after a plain `project init` refused "context source
root mismatch (expected \".../demo\", got \".\")", so the documented gate sequence could not start. The root
`project init` now records the installed config's project root
([rationale](rationale.md#the-installed-root-config-records-its-project-root)); `CLISpec` "project init records the
installed config's project root as its source root" and the `ContextSpec` assembler cases passed, 344 in that
selection.
With that repair, in the same guest on 2026-12-14, `project init --force` and `project up` exited 0 (06:27:29 to
07:45:55 UTC) through the whole VM chain: provider, share, alias, daemon, image, cluster, registry, chart, port and
accelerator daemon. The one kind node was limited to 5 CPU, 9 GiB memory and 18 GiB memory plus swap. The store held
owned `docker-daemon-v1`, `demo-incus-provider-v1`, `provider-guest-alias-v1`, `demo-provider-share-v1`,
`cluster-reconcile-v1` and `registry-deployment-v1` records. A second and a third `project up` exited 0 in about three
seconds without running a step or writing a record: the recovered cursor is past the chain.
`project down` then exited 0, releasing the cluster and registry records and stopping the guest. The `project destroy`
after it started the guest through its retained record and then refused "release predecessor is not owned": the
reverse grant handed the child the records `down` had released, and both the child and the root required a release
transition for them. Under `destroy`, and no other verb, a released record now has nothing left to release, on both
sides: failed-`Up` cleanup still refuses a record someone else released. The `RecursiveLifecycleSpec` case "a destroy
after down finds its cluster and registry records already released" reproduced the refusal before the change and
passed after it, and "a released prerequisite refuses the next grant and failed-Up cleanup refuses the foreign release"
still passes. The next live sequence (`init`, `up` 13:32:04 to 15:11:07 UTC, `down`, `destroy`) got further and refused at
the retained cluster: the child still ran its release, which found no ownership record because `down` had removed it.
Under `destroy` a released predecessor now runs nothing. The down-then-destroy case now leaves its cluster to the
core-managed reverse over a real ownership record, as the demo does.

The sequence after that (`init` 15:32:55, `up` to 16:54:14, `down`, `destroy` exit 0 at 16:55:16 UTC) completed the
`destroy` after `down` live. The `project up` after it refused "the prepared gate does not match the conflicting
resource settlement": `destroy` had deleted the VM and left its provider, share and alias records `owned`, and a new VM
reports the generation the old one had. The root's local reverse now publishes those releases
([rationale](rationale.md#the-root-records-the-release-of-what-its-own-reverse-deletes)). The case "a root provider is
recorded released by destroy and recorded again by the next up" failed with the record still `owned` before the change
and passed after it, over two cycles.

Open finding (2026-12-14): a `project up` directly after a successful `project down` refuses
`ModeReverseRootInProgress`. `down` leaves the Production lease bound for the `destroy` that may continue it, and fresh
`up` rebinds only a closed lease. No gate step or sprint deliverable runs that order. It also means no Production route
observes the restarted-daemon successor of Sprint 24.101 without an intervening `destroy`. Sprint 24.110 owns this.

Open finding (2026-12-14): a reverse refused after its operation was prepared leaves that operation
`EffectOutcomeUnknown`, and no verb recovers it. Retrying `project destroy` with the repaired binary over the store
the refused run left answered "operation project:deploy-registry is at unrecognised phase EffectOutcomeUnknown". The
guest's demo state was saved and reset before the next run. Sprint 24.111 owns this.

2026-12-14, the same sequence over the current tree: `init` exited 0 (17:30:17 to 17:33:56 UTC), `up` exited 0 (to
19:14:52), `down` exited 0 (to 19:15:13) and `destroy` exited 0 (to 19:16:03). After `destroy` the instance was gone,
the cluster, registry, provider, share and guest-alias records were `released`, and the Docker daemon record was
`owned`. The next `project up` started at 19:16:04 and passed the provider readiness successor that had refused. The
session ended and stopped it at about 21:04 UTC, before it exited. By then the VM was running, the one kind node had
started (20:46:35, limited to 5 CPU, 9 GiB memory and 18 GiB memory plus swap), and the cluster, registry, provider,
share and guest-alias records were `owned` again. That is not a completed run: run `project up` to exit 0 and the
closing `project destroy`, from a guest whose demo state has been reset.

2026-12-16, the sequence over the tree after the shared-publisher change: `project init --force` exited 0 (04:28:27 UTC)
and `project up` ran about 57 minutes through the nested VM's bootstrap (guest floor, toolchain, bootstrapper, the
in-VM project build and the Docker install), then exited 1 at 05:25:34 UTC at the project-container image build. Its
Docker build refused at the Dockerfile's copy of the quality tree: that path was not in the build context, because
neither stager (`runAuthenticatedDirectImageBuild`, `withAuthenticatedVmBuildSecrets`) copied it beside the core and demo
trees, although the core package now depends on the quality package and `demo/cabal.project` lists it. Sprint 24.101
records the repair of both stagers and the case that pins every Dockerfile copy to a staged path. The nested VM was left
running with its daemon and provider records `owned`. Over the repaired tree, `project init --force` exited 0 and a
repeated `project up` over that state refused after three seconds with “invocation command-051c6971… has already been
consumed”: a forward reservation is single-use and the failed `up` held it. `project destroy` then exited 1 after six
seconds. It started the running VM to reach its retained children, the VM's Docker had no `hostbootstrap-demo:local`
because the build that failed is the one that makes it, the child's handoff ended with “truncated message (expected 8
bytes, saw 0)”, and the reverse listed the steps that never ran as unsettled work: the accelerator daemon, port
exposure, chart, image push, registry, object store, kind cluster, context and source-copy nodes. That is the refusal the
Windows and WSL2 run above met, and its recovery was the same: the guest's demo state was saved to a tarball in the
guest and reset, and the sequence restarted from a clean state (`project init --force` 05:35:26 UTC).

2026-12-16, the repaired tree's sequence then completed in the same guest. `project init --force` exited 0 (05:35:26 to
05:35:30 UTC) and `project up` exited 0 (to 07:26:30 UTC, 1 hour 51 minutes): the nested VM's bootstrap, the in-VM
project build, the Docker install, the project-container image build over the repaired stagers (its in-image
`check-code` and warning-clean build passed), the object store, registry, image push, port exposure and the in-cluster
accelerator daemon. A second `project up` exited 0 in three seconds and wrote no record (63 records before and after).
`project down` exited 0 in 18 seconds, stopping the VM through its retained ownership record, with the registry and
cluster records `released` and the provider, share, alias and Docker daemon records `owned`. `project destroy` then
exited 0 in 43 seconds (07:27:10 to 07:27:53 UTC): it started `hostbootstrap-demo-vm` so its retained children could
be reached and deleted it through its retained ownership record, leaving the alias, provider, share, registry and
cluster records `released` and the daemon record `owned`, as on 2026-12-14. A `project up` from that state exited 0
(07:27:53 to 09:18:12 UTC, 1 hour 50 minutes) with all six records `owned` and the VM running; its one kind node, read
at 09:10:56 UTC, was limited to 5 CPU, 9 GiB memory and 18 GiB memory plus swap, in a VM of 6 CPUs and about 9.7 GiB
without swap. The closing `project destroy` exited 0 in 24 seconds (to 09:18:36 UTC) with the same five records
`released` and the daemon record `owned`, and the guest then listed no instance, no Docker container and no kind
cluster. The Incus-lane confirmation of the current tree that this sprint owed is met: `project destroy` reports that
it started the provider and settles every retained child. The two open findings above stay open in the phase's
Remaining Work: this sequence ran no `project up` directly after a `project down`, and no reverse was refused part way.

#### Remaining Work

None.

### Sprint 24.47: Revalidate the worked demo after shared guest setup changes [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/docker/wsl2-daemon.json`, `demo/test/` — the shared guest setup, the WSL2 Docker daemon configuration,
and S3 store image changed during live revalidation
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

The WSL-only Docker image-store choice and the portable S3 store deployment
change paths covered by this deferred phase. The earlier live worked-demo gate
no longer proves the resulting tree. Re-run this phase's complete declared gate
on a supported outer host before advancing the later acceptance phases.

#### Deliverables

- The static core and demo legs of this phase's gate pass against the changed tree.
- Production up, down, and destroy plus the full Harness matrix pass in the
  universal `linux-cpu` realization.
- The terminal ownership audit and this phase's covered-source digest are recorded.

#### Validation

The changed tree passes `cabal build all` from `demo/`, `cabal build all` and
`cabal test all` from `core/` (2,547 tests), and the demo's
`hostbootstrap-demo-test` (151 tests). The repository Python code check and
test suite also pass (251 tests). The live phase gate and covered-source
digest remain pending. The first fresh Windows/WSL2 `project up` run reached
Docker after a guest-native Haskell build and reported `overlay2` before its
published-base pull. That exact published digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`
pulled successfully. The project image then failed `check-code` because
Fourmolu required a different guarded-case layout in the new WSL driver check.
The source was formatted exactly as suggested and the published base image's
Fourmolu check passed against the host worktree. `project down` could not
reverse the failed up because build #3 had not produced `hostbootstrap-demo:local`.
The uniquely identified production guest and its protected state were archived
and reset; the live gate must be rerun on the formatted source.
After the formatting edit, `cabal build all` and `cabal test all` pass from
`core/` (2,547 tests), `cabal build all` and `cabal test all -j1` pass from
`demo/` (151 demo tests and 2,547 core tests), and the repository Python
code check and all 251 Python tests pass. This re-establishes the static
portion of the gate; the live legs remain pending.
The fresh production `project up` on Windows/WSL2 wall fence 41 exits 0:
the published CPU/amd64 base digest is pulled under `overlay2`, build #3
verifies its exported runtime and web bundle, Kind imports the project image,
the local registry push completes, and the host accelerator daemon reports
ready. `project down` also exits 0, releases the WSL2 wall, restores the
original `.wslconfig`, and stops the guest. `project destroy` exits 0 and
unregisters that guest. The post-production audit finds no active wall,
no WSL registrations or hostbootstrap processes, no active protected mode,
and `.wslconfig` at its original SHA-256. The full Harness matrix remains
pending.
The first matrix invocation refuses `0/10` before guest creation because the
generated production `.build/hostbootstrap-demo.dhall` from `project init`
still occupies the Harness output path. After confirming no active project
process or WSL registration, that generated config is archived outside the
repository at `C:\Users\Matt\AppData\Local\Temp\hb-recovery-archive-20260923\production-config-fence41.dhall`
with matching SHA-256; the operator test config remains present. The matrix
must be rerun with that output path free.
The rerun starts against the unchanged formatted source. Both fresh
`hello-world` generations reach assertions, then destroy their guest and
release the wall; the second leaves the harness ready to open
`hello-universe` under fence 44. This is partial progress, not the complete
`10/10` gate result.
The matrix then exits 1 with `5/12 passed`: all five `hello-world` checks
pass, but the first `hello-universe` guest's Docker 29.1.3 classic `overlay2`
pull of the published base fails after downloading every layer with
`layers from manifest don't match image configuration`. Its assertions are
broken and reverse teardown leaves protected ownership. A diagnostic retry
of the same `docker pull` in that retained guest succeeds at the exact
published digest. The error is in Docker's intermittent pull/unpack path;
this result does not close the phase.
Two further cold pulls of that digest pass after limiting the retained WSL2
guest to one concurrent layer download. The WSL2 daemon config now carries
that setting, and published-base pulls in WSL2 guests have a three-attempt
bound. The changed Haskell source compiles with `-Werror` and passes Fourmolu;
the complete static gate then passes on this tree: `cabal build all` and
`cabal test all -j1` from `demo/` (151 demo and 2,547 core tests),
`cabal build all` and `cabal test all` from `core/` (2,547 tests), the
repository Python code check, and all 251 Python tests. The failed guest's
274 protected-state files and wall record are archived outside the repository,
the wall restores to its original `.wslconfig` hash, and its uniquely
identified WSL registration is removed. The live gate remains owed.
The next fresh production `project up` reaches Docker `overlay2` at WSL wall
fence 45. Its first serialized published-base pull still fails with
`layers from manifest don't match image configuration`; the new bounded
retry reports the pull failure accurately and its second attempt succeeds
at digest `sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`.
The run proceeds to build #3; its terminal result and the matrix remain owed.
Production `project up` then exits 0. Build #3 verifies the exported runtime,
config, public keys, and web bundle; Kind imports the derived image and the
host daemon reaches ready. `project down` and `project destroy` also exit 0.
The audit finds no WSL registration, active wall, protected mode, or
hostbootstrap process, and `.wslconfig` matches its original SHA-256
`2986099D4E292ABED1BACBF7B7CB514188BAD4304F930800803A85470EE4E694`.
The generated production config is archived outside the repository with its
hash intact so the full Harness matrix can use the output path. That matrix
remains the open live leg.
The full matrix's first fresh `hello-world` guest (fence 46) pulls the
published digest on its first attempt, completes build #3 and assertions,
then destroys the guest and releases the wall. Its second fresh guest
(fence 47) reaches `overlay2`; its first published-base pull again fails
with the layer/configuration mismatch, while the bounded second attempt
succeeds at the same digest and proceeds to build #3. The matrix terminal
report exits 1 with `4/12 passed`. The second guest completes build #3 and
starts same-run restart, but `kind load docker-image hostbootstrap-demo:local`
exits 1 inside `project:push-image`. The parent reports a terminal callback
failure after acknowledgement; the retained lifecycle child record exposes
the actual Kind command refusal. Kind's detailed stderr is absent from the
record, so the lower-level import failure is unproven. Failed-Up unwind leaves
the child chain open; teardown and mode close cannot settle its protected
records, and `hello-universe` is refused. The failed guest was unregistered
and the wall restored; 240 protected-state files were archived outside the
repository after verifying the run identity. The WSL-only Kind image load
now has three bounded attempts and emits captured output on stderr for each
failed attempt. This source change compiles with `-Werror`; the full gate is
owed again.
The WSL-only Kind retry passes Fourmolu 0.19.0.1 with the repository style
contract, `cabal build all` from `demo/`, and `cabal test all -j1` from
`demo/` (151 demo tests and 2,547 core tests). The repository Python code
check and all 251 Python tests also pass. The separate core gate and fresh
live legs are in progress. The separate `cabal test all` from `core/` then
exits 0, including the core test suite and the expected skipped native
provider-live lane. The fresh production `project up` has acquired WSL wall
fence 48; its terminal result is pending.
The fence-48 production run exits 1 before Docker: GHCup's pinned GHC 9.12.4
installation exits 1 while `gmake install` copies libraries. Its generated
`make.log` and `ghcup.log` stop during installation without a reported make
error; the guest reports 68 GiB free disk and 9.2 GiB available memory, and
the kernel log contains no OOM kill. Subsequent Hyper-V Worker Admin event
inspection identifies a guest-reported CPU Machine Check Exception and
`Kernel panic - not syncing: Fatal local machine check` at 07:07 local time.
This explains the abruptly stopped installer. The physical or virtualization
fault beneath the reported machine check is not identified. This run never
exercises the new Kind import code and cannot serve
as live gate evidence. Its guest and protected records require the approved
reset before another pristine run.
The approved reset archives the fence-48 wall record, 22 protected-state
files, and the generated production config outside the repository; the wall
restore returns `Right ()`, the verified sole WSL GUID is unregistered, and
`.wslconfig` matches its original SHA-256. A new production attempt is
launched on the unchanged source.
That fence-49 production attempt also exits during GHCup installation, before
Docker. Its extracted GHC profiling archive is 595,591,168 bytes, whereas
the matching member in GHCup's digest-verified download is 617,432,916
bytes; `ranlib` on the extracted archive reproduces `State.p_o: file
truncated`, while the complete tar member passes `ranlib`. Hyper-V Worker
Admin records further guest-reported CPU Machine Check Exceptions and fatal
local machine-check panics at 07:18, 07:20, and 07:25 local time, including
during a direct diagnostic extraction. The run cannot validate the code;
further pristine WSL gates on this host need a stable host/virtualization
environment. The approved operator reset archived the fence-49 wall record,
22 protected-state files, and generated production config outside the
repository. Wall restoration returned `Right ()`, the verified sole guest GUID
`{9c5cb108-819c-4992-85bb-83a7e81090ff}` was unregistered, zero WSL
registrations remain, and `.wslconfig` retains its original SHA-256
`2986099d4e292abed1bacbf7b7cb514188bad4304f930800803a85470ee4e694`.
All four Hyper-V fatal events carry the same machine-check status word
`b200000080060001`; the Windows System log has no WHEA-Logger event in the
same two-day window. The host runs WSL 2.7.10.0, kernel 6.18.33.2-2, and
Windows build 26200.9457. A [Microsoft WSL issue](https://github.com/microsoft/WSL/issues/41649)
reports the same guest status word on another host across later WSL and kernel
versions; it does not establish this machine's underlying cause or a fix.
The previously used `matt-junction` Linux host is reachable but rejects the
available SSH identity with `Permission denied (publickey)`, so its `hb-linux-cpu`
guest cannot be used for the owed gate from this workspace.

The four saved panic dumps and matching Windows Resource-Exhaustion-Detector
events show a concrete host condition at each crash: system commit was
63.62–63.76 GiB against a 63.87 GiB limit. The Windows `psmux` client
`tmux.exe` (PID 11040) accounted for 44.24–45.77 GiB, while `vmmemWSL`
accounted for 7.49–8.63 GiB. The page file is automatically managed; its
limit had grown during the earlier runs. The dumps also contain an earlier
WSLg `Xwayland`/`dxgkrnl` warning. Commit exhaustion is established, but the
mechanism that reports it as a guest machine check is not proved.

A controlled fence-50 Production retry starts through the durable WMI launcher
outside the `psmux` process tree, with ten-second Windows commit and `psmux`
samples. The current Codex process itself runs in an attached `psmux` pane,
so that client cannot be restarted during this session. `project init`
passes. Fresh `project up` installs GHC 9.12.4, builds and installs the guest
binary, pulls base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`,
and reaches Docker build #3. No new guest machine-check or Windows
resource-exhaustion event appears. The attempt is deliberately interrupted
while the image's `check-code` runs: commit reached 23.008 GiB against a
23.347 GiB limit, and `psmux` private commit had grown from 0.07 to 1.67
GiB. Thus it establishes progress beyond the earlier GHC failure, not a
passing Production gate or an isolated no-`psmux` result. Normal `project down`
cannot enter the unfinished image, and `project destroy` refuses the
remaining reverse state. The run's 35 protected files, generated config,
and wall record are archived outside the repository. Wall restoration
returns `Right ()`; verified sole guest GUID
`{41d9da26-9ecd-412f-9c64-9183a67a1d6d}` is unregistered; zero WSL
registrations remain; and `.wslconfig` retains its original SHA-256 above.
The same attached `psmux` client continues growing after the WSL guest is
unregistered, reaching 2.13 GiB while system commit is 12.94 GiB of a
22.34 GiB limit. Its growth is independent of this live WSL guest.

After the operator resets `tmux`, a fresh fence-51 Production `project init`
passes and `project up` starts through the detached WMI launcher. The new
`tmux` client still hosts Codex and grows during the run. Guest GHC installation
and project-binary compilation pass; Docker starts with the WSL-only `overlay2`
store, pulls the published CPU/amd64 base at the digest above, and enters
image build #3. There is no new Hyper-V machine-check event or Windows
resource-exhaustion event. At the build's end, however, Cabal reports that
building `test:hostbootstrap-core-test` segfaulted. Guest `dmesg` records
`ghc_worker` signal 11 and a general protection fault in
`libHSghc-9.12.4-5301-ghc9.12.4.so`. The last sampled Windows commit is
18.011 GiB of 19.745 GiB, with the new `tmux` client at 1.935 GiB; guest
memory after failure has 9.1 GiB available and no OOM kill is recorded. This
attempt therefore fails at a compiler crash without reproducing the earlier
WSL kernel panic. The cause of that compiler crash remains unproven, and the
Production gate has not passed. `project down` cannot enter the unfinished
image; `project destroy` refuses `ModeReverseRootInProgress`. The 22
protected-state files, generated config, and wall record are archived outside
the repository under `failed-production-post-tmux-reset-fence51` with matching
counts and SHA-256 hashes. The core wall restore removes the active record;
the verified sole guest GUID `{fdafab47-5988-4be8-9038-4724a34ea5c0}` is
unregistered. Zero WSL registrations remain and `.wslconfig` retains its
original SHA-256 above. After recording this failure, `cabal test all -j1`
from `core/` passes all 2,547 core tests, including `DocValidatorSpec`; the
native provider-live lane takes its declared skip. `git diff --check` passes.

With the attached `psmux` client detached, the next fresh Production
`project init` passes and `project up` proceeds through guest GHC installation,
the project-binary build, the published CPU/amd64 base pull at digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`,
and the in-image `check-code` step that had segfaulted at fence 51. Windows
commit remains about 16.4 GiB of 19.745 GiB during the image build, with no
new machine-check or resource-exhaustion event. The run then exits 1 during
Kind rollout. The live pod is in `ImagePullBackOff`: Quay returns HTTP 401 for
the demo's `quay.io/minio/minio:latest` image. Direct pulls of a pinned MinIO
release from Quay and Docker Hub also fail. The parent reports a terminal
callback acknowledgement failure, but the pod event identifies the immediate
deployment failure. This run does not establish that `psmux` caused the earlier
GHC crash or WSL machine checks. Normal `project down` and `project destroy`
both exit 0; the audit finds zero WSL registrations, no active wall, and the
original `.wslconfig` SHA-256. The 99 generated protected-state records and
production config are archived outside the repository under
`failed-production-detached-client-20260924`, leaving their worktree paths free
for another run. The unavailable image dependency requires a portable S3 store;
the full live gate remains owed.
After recording this attempt, `cabal test all -j1` from `core/` exits 0,
including `DocValidatorSpec`; `git diff --check` also passes.
The demo now renders a versioned VersityGW POSIX-backed S3 Deployment in place
of the unavailable MinIO image. `docker manifest inspect` confirms that
`ghcr.io/versity/versitygw:v1.7.0` publishes linux/amd64 and linux/arm64
manifests. `cabal build all` from `demo/` passes with `-Werror`. The full
static and live gates must run against this new tree.
On 2026-09-24, the first Production run with that store passes `project init`,
`project up`, `project down`, and `project destroy` on native Windows/WSL2.
The guest pulls published CPU/amd64 base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`,
passes the in-image code check and export verification, and brings up
VersityGW `v1.7.0` and the registry as Ready Kind Deployments. The 16.3 GB
project image loads into Kind and pushes through the S3-backed registry;
the pushed manifest digest is
`sha256:81366613bb1b80ecd325e304cca4a3511a3a03643d06012d1ec3be9fdf00ccf5`.
The web endpoint and hidden Windows host daemon reach readiness. With no
attached `psmux` client, sampled Windows commit remains below 16.8 GiB of a
19.745 GiB limit during the build. Teardown releases the WSL wall, restores
the original `.wslconfig` SHA-256, and unregisters the sole guest. The 108
generated protected-state files and production config (SHA-256
`5EC0092759C6818DB0879C97399F5F33F345062781ADF06D5E8214378FBB0A22`)
are archived outside the repository under `production-versity-20260924` to
leave the Harness output path free. The complete matrix remains owed.
The complete Windows host static gate then passes against this source tree:
`cabal build all` and `cabal test all` from `demo/` (151 demo and 2,547
core tests), `cabal build all` and `cabal test all` from `core/` (2,547 tests,
including `DocValidatorSpec`), the repository Python code check, and all 251
Python tests. `git diff --check` passes. The full live matrix remains owed.
The fresh full Windows/WSL2 matrix started on 2026-09-24 and exited 1 on
2026-09-25 with `4/12 passed`. Its first `hello-world` generation (wall fence
54) built and deployed the image and passed the initial assertions. The
same-run restart for `durable-readback` created a second fresh guest (fence
55); that guest pulled the exact published CPU/amd64 base digest, completed
both project builds, and verified the exported runtime, config, keys, and web
bundle. Its `kind load docker-image` first failed while extracting layer
`sha256:593011a328f7a4180421214f7ebcaf88b70debf94326a0e3b0700c708f32daea`
because the node content store could not find that digest. Both bounded
retries then failed at `docker save` with `file integrity checksum failed for
"usr/lib/x86_64-linux-gnu/libclang-19.so.19"`. Thus the retained local Docker
image could not be exported; repeating Kind import of that same image did not
repair it. The lower-level cause of the fresh guest's local image corruption
is unproven. Failed-Up unwind left the child chain and protected effect record
unsettled, so teardown and mode close reported leaks and `hello-universe` was
refused. The guest was already destroyed, the global wall released, and the
original `.wslconfig` restored. With no WSL registration or hostbootstrap
process remaining, all 137 protected-state files were archived intact outside
the repository under `failed-versity-matrix-fence55-20260925.hostbootstrap`;
`wsl --shutdown` cleared the lingering utility VM. The final audit finds no
WSL registration, hostbootstrap process, active wall, generated run config, or
protected mode, and the `.wslconfig` SHA-256 is again
`2986099D4E292ABED1BACBF7B7CB514188BAD4304F930800803A85470EE4E694`.
The complete live gate remains owed.

The WSL2 bootstrap now checks the derived image with `docker save` redirected
to `/dev/null` before Kind or the registry exists. This reads every archived layer,
including base files that the runtime smoke test does not execute. On the
observed file-integrity-checksum class, it first refuses to clear an occupied
Docker daemon, then removes the guest's unused images and builder cache,
re-pulls the published base with digest verification, and
rebuilds. The repair is bounded to three builds in a project-owned WSL2
guest; other export failures retain their diagnostic and fail. This is a
recovery for the observed local image corruption, not a claim that its
lower-level cause has been identified. The revised source passes the native
Windows static gate: `cabal build all` and `cabal test all` in both `demo/`
and `core/` (151 demo, 2,547 core, and the native provider-live skip),
the Python code check and all 251 Python tests, Fourmolu 0.19.0.1 on the
changed module, and HLint 3.10 with no hints. A fresh Production run and the
complete live matrix remain owed on this changed tree.

The first fresh Production `project up` on the checksum-recovery change
stopped before Kind because its preflight used `docker save -o /dev/null`.
Docker refuses that character device as an output file. In the retained guest,
`docker save hostbootstrap-demo:local > /dev/null` completed successfully,
proving this attempt's image was exportable. The preflight now uses that
redirection, and `cabal build all` in `demo/` passes. Normal `project down`
released the WSL wall and restored the original `.wslconfig`, but `project
destroy` stopped because the guest's durable alias path was a directory where
its ownership record expected a symbolic link. Recovery and the full live gate
remain owed.
The sole WSL registration matched the demo guest and GUID
`{b11e094b-84b6-4aab-8dc8-8e68e22b87b6}`; 84 protected-state files,
both generated configs, and the generated keys were archived intact outside
the repository under `failed-integrity-preflight-20260925`. The approved
operator reset unregistered that guest and shut WSL down. The terminal audit
shows no registered distribution, and `.wslconfig` still hashes to
`2986099D4E292ABED1BACBF7B7CB514188BAD4304F930800803A85470EE4E694`.

The next fresh Windows/WSL2 Production sequence on the corrected preflight
passed `project init`, `project up`, `project down`, and `project destroy`.
The guest pulled the published CPU/amd64 base digest
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`;
`docker save` over the entire derived image and the exported-runtime probe
both passed. Kind's first import failed with a missing containerd content
digest `sha256:9f522cd6153474e0565bf0d2dd54e8b52ab08c80d6b1a64487f523fe3a866fc6`.
The declared retry recovered: the image loaded, the in-cluster push returned
manifest digest
`sha256:449768998ad08b5bd2db741d9719adc3bcdc15bf62ff54f2405dd22b74efd19d`,
and the web service and host daemon reached readiness. `project down`
released wall fence 57 and restored the original `.wslconfig`; `project
destroy` unregistered the sole guest. The host has no WSL registration or
hostbootstrap-demo process, and `.wslconfig` again hashes to
`2986099D4E292ABED1BACBF7B7CB514188BAD4304F930800803A85470EE4E694`.
The 108 protected-state files, generated Production config (SHA-256
`5EC0092759C6818DB0879C97399F5F33F345062781ADF06D5E8214378FBB0A22`),
and generated keys were archived intact outside the repository under
`production-integrity-redir-20260925` to leave the Harness output path
pristine. The full Harness matrix remains owed.
The complete Windows/WSL2 Harness matrix was launched durably at
2026-09-24 23:20 EDT under `phase24-integrity-redir-matrix-20260925`.
Its first `hello-world` generation is `run-1a4ccab22128` and acquired wall
fence 58. The Python host checks on this tree pass (`ruff`, Black, mypy,
251 tests), as do `cabal build all` in `core/`,
`cabal test hostbootstrap-demo-test` in `demo/` (151 tests), and
`git diff --check`. `cabal test all` in `core/` also exits 0, including
the core suite and native provider-live refusal. The matrix outcome remains
pending.
The matrix's first guest at fence 58 pulled the expected published base,
passed the full derived-image archive check, loaded and pushed the image
(manifest `sha256:f87877ead41b6002af4776b1677d2484c027a3a21e23ce379a3b1b6e7a37fe23`),
and reached web and daemon readiness. The Harness opened `hello-world`
assertions, destroyed that guest, restored the WSL wall, and began its
same-run restart at fence 59. The complete matrix result is still pending.
After the README frontier update, `cabal test all` from `demo/` passed again:
151 demo tests and the 2,547-case core suite, including `DocValidatorSpec`.
The second matrix guest at wall fence 59 passed the WSL2 project-image archive
and exported-runtime checks. Its first Kind image import reported missing
containerd content digest
`sha256:9f58ca9c5ce6715bba03208cd6974205b75a52ec2485e10a402153262859a28a`;
the declared retry recovered. The web service and host daemon reached readiness,
the Harness opened the restarted `hello-world` assertions, and normal destroy
released the wall. The same matrix then began its third fresh guest at fence 60
for `hello-universe`; the complete result remains pending.

On 2026-09-30 UTC the native x86_64 Linux visit to `matt-junction` (Ubuntu 24.04.5 LTS, Linux
7.0.0-31-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1) runs this phase's complete
gate against the covered source the Windows visit left, which measures
`04d0e9d3f27226ba03e1546b3bc6ea9b631dd2443e18f64e965bcf4037184d8e`. The host static legs pass on
`matt-junction`: from `core/`, `cabal build all` and `cabal test all` (2,552/2,552 in 216.68 seconds);
from `demo/`, `cabal build all`, `cabal test hostbootstrap-demo-test` (151/151), and `cabal test all -j1`
(151/151 demo cases in 0.83 seconds and 2,552/2,552 core cases in 204.28 seconds); and from the repository root,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
(251/251 in 1.55 seconds). Both Cabal workspaces run the provider-live component to its declared
no-request refusal. Fourmolu 0.19.0.1 and HLint 3.10 report no change and no hint over `demo/src` and
`demo/app`, the scope of the image's own `check-code`. The live legs run in the existing `hb-linux-cpu`
guest from a pristine demo state: the 2026-09-17 tree and its `.build`, `.hostbootstrap`, `.data`, and
`.test_data` are archived outside the repository, the nested provider inventory is empty, and the guest's
tree measures the same covered digest as the host's. The guest reaches its package mirrors only after
non-persistent `DOCKER-USER` accept rules on `matt-junction` let `incusbr0` traffic past Docker's
`FORWARD DROP` policy; that host firewall state is outside the repository and the gate. The guest runs Ubuntu 24.04.5 LTS on Linux 6.8.0-139-generic with
16 vCPU and 32 GiB, Incus 6.0.0, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.4.3, and Python 3.12.3, and
`doctor` reports `substrate: linux-cpu (amd64)`.

The repository Python bootstrapper's Production sequence passes in that guest:

| Command | Result | Duration |
|---------|--------|----------|
| `project init` | exit 0 | 1,123.17 s |
| `project up` | exit 0 | 2,539.68 s |
| `project down` | exit 0 | 22.69 s |
| `project destroy` | exit 0 | 35.09 s |

`project init`'s duration is the cold host-native build of the project binary inside the guest; the
sibling config it writes measures `b949ceb3c943ec9b04206b4cbdd2fcf8d2a80da03236745450556c60ae2dcae1`.
Up provisions the nested Incus guest, builds the binary there, pulls published CPU/amd64 base
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, and verifies the derived
image's exported runtime, config, public keys, and web bundle before descending into it. The VersityGW
store reports ready at `object-store.default.svc:9000` with its `registry` bucket, the registry rolls out
behind a runtime-assigned loopback exposure, the image loads into Kind and pushes as manifest
`sha256:a6dfd7e7403ab260f2babe1521168e9b9fc98d74ab6b27f508da58679ff13c50`, the web service answers at its
resolved endpoint, and the in-cluster accelerator daemon rolls out. Down stops the guest through its
retained ownership record; destroy starts it so its retained children can be reached, then deletes it
through that record. The Production audit finds an empty nested provider inventory, the Production lease
`closed`, its reverse root terminal, and no mode record; Production durable data remains, as `destroy`
intends. The
generated Production config is archived outside the repository with its hash intact, and `test init`
writes the operator test config at `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.

The complete `test run all` starts at 05:04:02 UTC and exits 0 with `test report: 10/10 passed` in
10,976.15 seconds (3 hours 2 minutes 56 seconds). Both `hello-world` (`run-59b4fb85ecb`) and
`hello-universe` (`run-a52709f83c4`) pass `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence`, and `durable-readback`, the last across a settled destruction and a fresh
same-run recreation. Each of the four pristine generations pulls the published CPU/amd64 base digest
above, verifies the derived image's exported runtime, config, public keys, and web bundle, brings up the
VersityGW store with its `registry` bucket, loads the image into Kind and pushes it through the
S3-backed registry, and deletes its guest through the retained ownership record:

| Variant and run | Generation | Pushed manifest digest |
|-----------------|------------|------------------------|
| `hello-world`, `run-59b4fb85ecb` | 1 | `sha256:eca2b198af87aae1480557c87bc227d07f3d45305ed4f9ffa9e52da27bbf3c39` |
| `hello-world`, `run-59b4fb85ecb` | 2 | `sha256:4ef4cfdac1a76cef29d8b76f50ec3634485bb74cd39512feea463afdbab151a3` |
| `hello-universe`, `run-a52709f83c4` | 1 | `sha256:4623b1b7fc253d00b566139b7b614b5044a43ad819c0ed8975b30c23149d51b9` |
| `hello-universe`, `run-a52709f83c4` | 2 | `sha256:b059c25f9ef369335c7659fbaeac593b4f0ea4857dbf67322b7f81007e66dcde` |

The terminal audit at 08:06:58 UTC finds no nested Incus instance, both Harness leases `closed` at
generations 7 and 11, both profiles `available` at generations 6 and 10, and no mode, generated-config
ownership, or data-root ownership record. The generated config is absent, `.test_data` exists and is
empty, the operator test config retains its exact hash, and no project process remains. The 47 covered
files remeasure to that dated run's original digest on both the gate host and `matt-junction`. The current-source
baseline gate is complete.

#### Remaining Work

None.

### Sprint 24.48: Teardown verifies the current protected ownership stores [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Make the Harness's terminal ownership assertion inspect the protected daemon claims and WSL wall
receipt used by the current lifecycle, so obsolete paths cannot admit a false clean teardown.

#### Deliverables

- The daemon assertion takes the current protected operation entry and refuses a retained owner or PID.
- The Windows assertion inspects the current protected global-wall active record.
- Regression cases exercise retained current records, a held operation, and released ownership.

#### Validation

On 2026-10-15, the correction passes the complete native Windows host static gate. The audit finds
`verifyHarnessTeardown` checking removed daemon owner/operation directories and `global-wall.record`
instead of the current daemon `.claims` and per-user `global-wall` protected stores. The assertion
now observes the daemon's existing owner record and the production wall-location API under their
protected entries. Windows profile selection uses `USERPROFILE`, matching the wall backend.

The retained fence-61 wall is settled through `restoreCurrentUserGlobalWall`, invoked through
`cabal exec -- ghci` with the demo's exact owner, specification, reservation, receipt, and managed
body. This typed recovery restores the original file identity and hash, clears the active wall and
retained origin pathname, and preserves the monotonic fence. Eight observer regressions exercise
retained current records, held entries, PID-only residue, released records, never-used stores, and
failed store opens. Fourmolu 0.19.0.1 and HLint 3.10 pass over both edited files;
`git diff --check` passes.

The first demo workspace attempt exits 1 because two new specs treat the compare-and-swap result
as a record rather than the record version it returns. Both specs now pass that version directly
to `ExpectVersion`. Its passing 2,547-case core component in 404.83 seconds does not establish a
passing composed gate; the final complete workspace pass below includes the corrected specs.

The final native gate passes all declared legs:

- From `core/`, `cabal build all` passes warning-clean, followed by
  `cabal test all --test-options=--hide-successes` at 2,547/2,547 in 403.76 seconds after resolution
  of the newer compatible dependency graph. The initial core run also passes 2,547/2,547 in
  535.81 seconds, including `DocValidatorSpec`.
- From `demo/`, `cabal build all --builddir=.build/host-static` passes warning-clean, and
  `cabal test all --builddir=.build/host-static --test-options=--hide-successes` exits 0 with
  159/159 demo cases in 5.60 seconds and 2,547/2,547 core cases in 384.59 seconds. The isolated
  build directory keeps this gate separate from the concurrent bootstrapper's executable build.
- Both Cabal workspaces pass the provider-live component's declared no-request refusal.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes, and
  `poetry run python -m hostbootstrap.test_all` passes 251/251 in 11.29 seconds.

No production source changes follow the final passing gate.

#### Remaining Work

None.

### Sprint 24.49: Validate the corrected teardown in the complete worked demo [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/engineering/wsl2.md`,
`documents/architecture/durable_state.md`, `documents/operations/demo_runbook.md`

#### Objective

Run the phase's complete declared gate after correcting its terminal ownership assertions.

#### Deliverables

- Production up, down, and destroy pass through the supported Windows/WSL2 baseline realization.
- The complete Harness matrix passes with a terminal ownership and wall audit.
- Gate evidence records the actual commands and the remeasured covered-source digest.

#### Validation

Completed on 2026-10-16 UTC after the 2026-10-15 Windows visit: the corrected tree passes the
complete native Windows and x86_64 Linux static gates, the supported Windows/WSL2 Production
`init`/`up`/`down`/`destroy` sequence, and the complete Harness matrix at `10/10 passed` with exit 0.
Both the Production and final Harness ownership/wall audits pass.

The phase's 29 roots cover 862 authored files: the full live gate's compiled core/consumer components,
package/project and bootstrap metadata, chart/browser/SPA and style/build-context inputs, plus the
static gate's source, tests, schemas, and inspected cluster fixtures. They measure
`25747980e634fb9c9e40bb61d7d28a1479c784607f30fb93a37dd7c70691db19`.
The post-gate measurement on 2026-10-16 is identical; source and authored fixture bytes remain
unchanged throughout the live runs. The earlier 47-file
subset measurement `cbafd88a0d75bfa414560f90c2a7fb4265db1fbf835ac1d29a3ee56ff4d564f1` retains
its narrower provenance.

The final Windows static gate passes core build and 2,547/2,547 core cases in 403.76 seconds;
the isolated demo build and full workspace pass 159/159 demo cases in 5.60 seconds and 2,547/2,547
core cases in 384.59 seconds. Python code checks and 251/251 tests in 11.29 seconds pass.
Sprint 24.48 records the exact commands and the corrected first spec compilation failure.
The first closure documentation check refuses a row that records the complete workspace test but
omits the separately named `cabal test hostbootstrap-demo-test` leg. That exact target is rerun with
`--builddir=.build/host-static --test-show-details=direct --test-options=--hide-successes` and passes
159/159 in 5.55 seconds; the evidence row now records both actual commands.
The closure `DocValidatorSpec` rerun passes 11/11 in 5.43 seconds, checking status harmony,
complete gate-command evidence, and the current covered-source digest.
The complete Linux gate in the Production guest exits 0 at 21:41:23 UTC after 1,214.41 seconds:
core build and 2,552/2,552 cases in 327.64 seconds; the complete demo workspace at 159/159 in
2.08 seconds plus 2,552/2,552 core cases in 326.72 seconds; Python code checks and 251/251 tests
in 3.31 seconds. Both workspaces on both hosts report the provider-live component's declared
no-request result.

All live commands use this checkout's repository Python bootstrapper,
`poetry run hostbootstrap run --project-root demo`, on `DESKTOP-R6BTBVS`.
`project init` exits 0 at 20:30 UTC and writes the Production sibling config with SHA-256
`5ec0092759c6818db0879c97399f5f33f345062781adf06d5e8214378fbb0a22`.
The source-built executable retains SHA-256
`b0a46ea3e9090221811bc925e0e280c365b34845032210d763f2868e90d1458f`;
the operator test config retains SHA-256
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.

Production `project up` starts at 20:31 UTC through the harness-owned WMI durable launcher, label
`phase24-production-up-20261015`, and exits 0 at 21:19:07 UTC after approximately 47 minutes 42 seconds.
It acquires wall fence 62 and creates `hostbootstrap-demo-vm`, Ubuntu 24.04.5 LTS on kernel
6.18.33.2-microsoft-standard-WSL2. Observed allocation is six CPUs, 10,184,824 kB memory, and an
83,955,703,808-byte formatted filesystem from the declared 80 GiB VHD; the managed wall sets
six processors, 10 GB memory, 10 GB swap, and both 21,600,000 ms idle timeouts.
Docker uses `overlay2` and pulls published CPU/amd64 base
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`.
The derived image is `sha256:b6c94394b6d0efc4ee9e21e5733275f15be2262be6d4e158837c6127a1a0225f`.
Its code checks, archive integrity, and exported runtime/config/public-key/web-bundle verification
pass; Kind imports it and all three application deployments become ready. Requests through the
runtime-assigned relay prove CUDA arithmetic and Float32 rounding. Sprint 28.5 records the native
Windows worker and loopback placement observations.

Production `project down`, durable label `phase24-production-down-20261015`, exits 0 at 21:44:23 UTC
and restores the wall before stopping the guest. `project destroy` exits 0 at 21:45:10 UTC and
unregisters that exact guest. The verified Production sibling config is removed through the
runbook's operator step before Harness admission.
The 21:46 UTC audit finds the Production lease closed (record version 5, epoch 3), its consumed
profile retained, no ephemeral mode/config/data-root records, no daemon PID/current protected owner
or native worker, and no WSL registration. The wall is inactive at fence 62 and the original
`.wslconfig` hash and Windows file ID are restored. The operator test config is unchanged,
`.test_data` is empty, and Production `.data` is preserved. Governed durable-state, WSL2, and runbook
prose reflects the managed-alias and restore-before-shutdown contracts; focused documentation
checks pass on Windows and Linux.

The complete `poetry run hostbootstrap run --project-root demo test run all` matrix starts at
2026-10-15 21:46:23.514 UTC through WMI durable label `phase24-matrix-20261015`, PID 31600.
Both `hello-world` generations belong to `run-6b565ce5808`:

- Fence 63 publishes image `sha256:cb897da5442f89b4d45d9ac028e6bf265a4414cfa66f01aebdf51e6b8759eff1`,
  first observed through its verified public web activation manifest at 22:32:48.056 UTC.
- Its engine-owned reconstruction at fence 64 publishes
  `sha256:0bf2239bf5dbe15736c82cd75ed5fc94f6fc35d54c0789dc9403b984bd659294`,
  first observed at 23:19:31.672 UTC.

After world teardown restores the wall, `hello-universe` starts as `run-bcec61e1608` at fence 65,
with WSL GUID `{b7955e79-55ea-46e9-9e16-9700c92cd8ea}` observed at 23:20:14.528 UTC.
Both universe generations complete, with the final recreation at fence 66. The matrix exits 0 at
2026-10-16 00:53:07.207 UTC after 11,203.69 seconds (3 hours 6 minutes 43.69 seconds), reporting
`10/10 passed`: pristine bootstrap, web build, end-to-end tabs, registry persistence, and durable
readback all pass for both variants. Sprint 28.5 holds all four exact image IDs, guest identities,
verified public manifests, and actual published-base pulls.

The final read-only audit passes at 00:55:51 UTC. Both Harness leases are Closed at record version 6
(epochs 7 and 11); their retained Available profiles are record version 3, epochs 6 and 10, with
forward lease version 4. The final destroy invocation advances the lease generation, and terminal
close advances its version again; Sprint 28.5 records the audit helper's corrected comparison.
There are no ephemeral mode/config/data-root records, generated project config, daemon PID/current
protected owner, native worker, or WSL registration. `.test_data` is empty, Production `.data` is
preserved, and the operator test config hash is unchanged. The wall is inactive at fence 66, with
original SHA-256 `2986099d4e292abed1bacbf7b7cb514188bad4304f930800803a85470ee4e694`
and Windows file ID `0x00000000000000000061000000023bde` restored. After wall restoration and
an empty WSL inventory, the supported `wsl.exe --shutdown` exits 0; host process observation confirms
the empty utility VM is stopped.
The Harness itself proves protected-entry release through the corrected production observer; the
external audit does not claim an independent entry-lock probe.

The preceding baseline pass retains its original narrower scope: `demo/src` `demo/app` `demo/test` `demo/docker` `core/hostbootstrap-core/src/HostBootstrap/Lifecycle` `core/hostbootstrap-core/src/HostBootstrap/ProjectPlan`.
Its dated evidence and original digest remain unchanged:

- 2026-09-30 ; `hb-linux-cpu`, an Ubuntu 24.04.5 LTS guest, Linux 6.8.0-139-generic
  x86_64, 16 vCPU and 32 GiB, reused with an empty nested provider inventory under Incus 6.0.0 on `matt-junction`
  (x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-31-generic) with nested virtualization, running GHC 9.12.4,
  Cabal 3.16.1.0, Poetry 2.4.3 and Python 3.12.3, where `doctor` reports `substrate: linux-cpu (amd64)` ;
  repository Python bootstrapper `poetry run hostbootstrap run --project-root demo project init`,
  `poetry run hostbootstrap run --project-root demo project up`,
  `poetry run hostbootstrap run --project-root demo project down`,
  `poetry run hostbootstrap run --project-root demo project destroy`,
  `poetry run hostbootstrap run --project-root demo test init`, then
  `poetry run hostbootstrap run --project-root demo test run all` from a pristine demo state, with
  `cabal build all`, `cabal test hostbootstrap-demo-test`, and `cabal test all -j1` from `demo/` and
  `cabal build all` and `cabal test all` from `core/` plus
  `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
  on the x86_64 Linux gate host `matt-junction` ; pass ;
  covers 04d0e9d3f27226ba03e1546b3bc6ea9b631dd2443e18f64e965bcf4037184d8e

The exact 2026-10-16 gate-evidence row is retained for the source that run exercised.
The later formatter update does not restamp this result:

- 2026-10-16 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 Home 10.0.26300.9457,
AMD Ryzen 7 5700G, 63.87 GiB, RTX 3090, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.4.1, Python 3.14.7,
with Ubuntu 24.04.5 LTS/WSL2 6.18.33.2, 6 CPUs, 10 GiB memory and 80 GiB VHD ;
`cabal build all` and `cabal test all --test-options=--hide-successes` from `core/`,
`cabal build all --builddir=.build/host-static` and
`cabal test all --builddir=.build/host-static --test-options=--hide-successes` and
`cabal test hostbootstrap-demo-test --builddir=.build/host-static --test-show-details=direct --test-options=--hide-successes`
from `demo/`,
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
from the root, plus repository-bootstrapper `poetry run hostbootstrap run --project-root demo project init`,
`poetry run hostbootstrap run --project-root demo project up`,
`poetry run hostbootstrap run --project-root demo project down`,
`poetry run hostbootstrap run --project-root demo project destroy`,
`poetry run hostbootstrap run --project-root demo test init`, and
`poetry run hostbootstrap run --project-root demo test run all` (`10/10 passed`, exit 0),
followed by the terminal ownership/WSL wall audit ; pass ;
covers 25747980e634fb9c9e40bb61d7d28a1479c784607f30fb93a37dd7c70691db19

#### Remaining Work

None.

### Sprint 24.49a: Meet the compatible Haskell formatter contract [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/languages/haskell.md`, `documents/engineering/testing.md`

#### Objective

Apply the committed Haskell style to the demo's typed values and source checks.

#### Deliverables

- Express the demo chart values through local `valueLines`, preserving the exact generated text and
  satisfying both Fourmolu 0.19.0.1 and 0.21.
- Validate the source-only change with the host static gate; Sprint 24.50 separately owns live confirmation.

#### Validation

On 2026-10-16, the canonical publication preflight passes all formatter roots with Fourmolu 0.19.0.1
and all linter roots with HLint 3.10; the demo source/app roots also pass Fourmolu 0.21. The native
macOS core build and complete demo workspace build/test pass, including 159/159 demo cases in
5.51 seconds and its core component. After the source edits settle,
`cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/` exits 0 with
2,552/2,552 in 453.84 seconds plus the provider-live component's declared no-request result.
`poetry run python -m hostbootstrap.check_code` passes, and
`poetry run python -m hostbootstrap.test_all` passes 251/251 in 1.89 seconds. The existing governed
Haskell style and testing pages describe this policy accurately and need no contract change.

#### Remaining Work

None.

### Sprint 24.49b: Scope extension pragmas to the branches that use them [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/ownership/HostBootstrap/Ownership/Posix.hs`,
`core/hostbootstrap-core/internal/ownership/HostBootstrap/Ownership/Row.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/languages/haskell.md`, `documents/engineering/testing.md`

#### Objective

Keep the Windows refusal branches' required language extensions while allowing the POSIX lint
preflight to reject unused pragmas. This sprint owns two production source modules.

#### Deliverables

- Guard `EmptyCase` in the POSIX ownership module with the existing Windows CPP condition, retaining
  the extension required by its Windows empty cases.
- Guard `OverloadedStrings` in the ownership-row selector with the Windows condition that uses it.
- Validate the source-only change with the host static gate; native Windows confirmation remains
  owned by the [Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), and Sprint 24.50
  separately owns the live worked-demo confirmation.

#### Validation

On 2026-10-16, both modules pass focused Fourmolu 0.19.0.1 and HLint 3.10 checks. The finalized
pragmas compile in the native macOS core build and complete demo workspace build/test; its core
component and 159/159 demo cases pass. The subsequent native
`cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/` exits 0 with
2,552/2,552 in 453.84 seconds plus the provider-live component's declared no-request result.
Both Python host-static commands pass, with 251/251 tests in 1.89 seconds. The same current source
also passes the complete arm64 Linux static gate. These are POSIX-host
confirmations; the reopened Windows acceptance retains its own required native run. The governed
style and testing contracts remain accurate.

#### Remaining Work

None.

### Sprint 24.50: Revalidate the worked demo against the complete authored source [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/operations/demo_runbook.md`

#### Objective

Re-establish this phase's complete gate after the formatter and conditional-pragma work owned by
Sprints 24.49a and 24.49b, the assertion-frame durable-root adoption owned by Sprint 24.38,
and the absent-provider reverse admission owned by Sprint 24.46.

#### Deliverables

- The complete host static gate, core build, demo build, and focused demo suite pass against the complete authored tree.
- Production init, up, down, and destroy pass through a supported universal `linux-cpu` realization,
  followed by the complete Harness matrix reporting `10/10 passed`.
- Terminal ownership, Production-data preservation, and ambient-state restoration are audited, and
  dated gate evidence records every declared leg and a fresh measurement over this phase's evidence paths.

#### Validation

**2026-10-20 — complete phase gate passes.** Sprint 24.46 records the complete native
host static gate and actual absent-Lima callback probe. That static run records no source digest of its own;
the covers digest below is the 16:36 UTC pre-initialization measurement and the post-matrix re-measurement,
so the plan ties the static legs to those bytes by date and host only. Before Production initialization, the
29-root, 862-file source scope measures
`0b27634921cf2e486ef70fcefcc27943206f30197760b685a60ec81d247f80e7`.
All four demo generated-state roots are absent, as are installed identities and Lima instances.
The fresh 16:36 UTC ambient baseline contains the running Colima `default` profile
(9 CPUs, 32 GiB memory, 512 GiB disk), Docker context `colima`, and 38 Docker containers,
including the separately owned arm64 Linux static-gate container. Unrelated workloads are
preserved against this pre-live baseline. The explicit CPU/arm64 rolling-base pull resolves
`sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`, and Phase 23's
input digest remains unchanged. Repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo project init` starts at 16:36:29 UTC;
its cold local store resolves against Hackage index state `2026-10-20T12:40:44Z`.
Initialization exits 0 at 17:02:09 UTC after 1,540.15 seconds. The installed binary measures
`60ff3279b02f88ccce2e43e21a66270973528460946780fae49646d0bab682fe`, and the generated
Production config measures `6d5fdb277fbf7a775689f22686c987c5efa923a4611ce7b418d9b4ec9ca06990`.
The five installed identity artifacts are regular, single-link, 32-byte mode-0600 files;
their hashes and file metadata are retained for subsequent comparison. At this checkpoint,
test config, `.hostbootstrap`, `.data`, `.test_data`, and Lima instances are absent.

Production `project up` runs from 17:03:15 to 17:36:29 UTC and exits 0 in
1,994.18 seconds. The native VZ/aarch64 Lima guest has the declared 6 CPUs, 10 GiB memory,
and 80 GiB disk; its machine identity is `a23a05228b31446f83194b64d7573d33`.
Its staged source independently matches the pre-gate Phase 24 scope and the Apple live scope
`ecf6b4522ebbd983f3f702fe6b95e14c7d1c3843811b7fb0c781b3a5a094d0e7`.
The container quality gate and exported-runtime/configuration/public-key/web-bundle verification
pass, producing derived image
`sha256:57c4024a5140c161fcea49f7f3eaf4bd2f4da357749f21b6a03321de229adc76`.
The command reports web readiness at `http://127.0.0.1:32769/` and host-daemon readiness at
`ws://127.0.0.1:32771/api/accelerator/daemon`, PID 8118. An independent observation finds all
12 pods Running and Ready and the daemon reparented to native host PID 1. The independent
17:42:09 UTC application probes pass: the authenticated web exposure returns HTTP 200;
`/api/budget` confirms the declared budget fits; accelerator addition of 1.5 and 2.25 returns
3.75 with backend `apple-metal` and artifact fingerprint `a2d3bf4f0f5612bb`. The daemon launches
a native arm64 Mach-O worker. Marker POST and GET both return `hostbootstrap-destroy-up-v1`,
and the canonical `.data/web/marker` has SHA-256
`05932ad6080575c3081d3870d02780bd1e2750c039f2e4cee37a69de1eeb1c21`.
Binary, Production config, and all five identity artifacts exactly match the post-init metadata
and hashes.

Canonical `project down` exits 0 at 17:47:05 UTC in 285.56 seconds, including a stale-index
refresh to `2026-10-20T17:20:44Z` and its affected dependency rebuild. This rebuild legitimately
replaces the installed executable bytes with SHA-256
`dfbc5f5b798c54f32d3f46a55b91cd2c9d1146d06035fec711dad3649401ced2`;
its inode and size remain the same, and all five identity artifacts and the Production config
retain their complete post-init hashes and metadata. The provider is observed Stopped with
the same directory identity and declared budget. Canonical `project destroy` starts at
17:47:50 UTC to reopen the retained frame for terminal child release.

`project destroy` exits 0 at 17:48:04 UTC in 14.04 seconds. The independent observer sees
the original provider directory inode 480937611 transition Stopped → Running → absent;
the command explicitly starts the stopped frame before releasing its retained children.
The 17:48:26 UTC terminal audit passes: the actual Production lease is Closed at version 5,
epoch 3; its profile remains Consumed at version 2, epoch 1; the project journal is Closed
at version 2; the reverse root is Terminal Destroy at version 6; and the coordinator is Idle
at version 45, sequence 22. No mode, config/data-root ownership, provider directory,
daemon claim/witness, or project process remains. The complete retained `.data` tree has
40 entries (15 directories and 25 regular files), 10,535 file bytes, no symlinks, and
descriptor-relative no-follow fingerprint
`85f63dc8237b2d735ad25ca14596d11b30097554d7b52b26be64194120374441`.
The marker retains its content and inode 480945445. This complete tree and the terminal
record hashes are the preservation baseline for the Harness leg.

Only the verified generated Production sibling config is removed. Canonical `test init`
exits 0 at 17:48:57 UTC in 2.32 seconds and writes the 236-byte operator test config,
SHA-256 `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
The installed executable and all five identity artifacts match the post-Production snapshot.
The source scopes still match their pre-gate measurements; Lima is empty, and ambient
Colima/Docker inventories and configuration hashes match the pre-live baseline. The matrix
starts at 17:49:19 UTC with 652.25 GiB free, against its declared 6-CPU/10-GiB/80-GiB budget.
The matrix result and terminal preservation audits are recorded after the per-generation checkpoints.

The first Harness generation is observed at 17:49:33 UTC for `hello-world`, run
`run-3f91a394f28d8`: fresh machine identity `4b75e581ad5b42e1ac4cff747f75f799`,
provider directory inode 480962371, and the declared 6-CPU/10-GiB/80-GiB budget.
Its physical run root matches the protected data-root ownership, and both staged source
scopes match the host at 17:49:44 UTC. It starts with no project binary, images, or containers.
Its guest-native build is complete by 18:05:38 UTC, with 152 core and 11 demo object files.
The explicit base pull returns the published CPU/arm64 digest, and the derived image passes
the container quality gate and exported runtime/config/public-key/web-bundle verification
by 18:16:39 UTC. The independently observed image is
`sha256:5f26dabda263e1eb38e8c8041ea2ee244fb0522bd0b9943b59d9960f262093c1`.
The first native daemon is Ready by 18:21:43 UTC and its Metal worker is observed at
18:21:48 UTC. The engine then performs the same-run destroy/recreate. The independent
18:23:18–31 UTC gap audit observes the exact marker under run-root inode 480962139,
marker inode 480981023, with the expected bytes and SHA-256
`05932ad6080575c3081d3870d02780bd1e2750c039f2e4cee37a69de1eeb1c21`.
Its identity/content survive the first provider's removal and the replacement's startup,
before that fresh guest has an application. Marker permissions change from 0644 to 0666
during declared re-preparation; the run root remains 0700. The first daemon and worker
are absent by 18:23:25 UTC. Generation 2 has fresh provider directory inode 480981109
and machine identity `236d0aaf2f374bbfa09751e6d352f572`; it is up and staging the same
run's source/config by 18:26:22 UTC.
Both staged source scopes match again. Generation 2 completes its guest-native build by
18:41:49 UTC, pulls the same published base, and passes the container quality gate and
exported-runtime/config/public-key/web-bundle verification by 18:54:50 UTC. Its independently
observed derived image is
`sha256:4cf11e4f0b16002c2d2996a0b87e376585f397d17145becce289ad22c025cfb7`.
Its application redeploys for the same-run after-restart assertions.
At 18:52:04 UTC an independent mid-matrix audit confirms the entire Production `.data`
fingerprint and metadata remain unchanged, as do its terminal lease/profile/reverse-root/
journal/coordinator record hashes. The installed binary, all five identity artifacts, and
operator test config also match their preservation snapshots. This mid-matrix checkpoint is
not the matrix's final audit, which is recorded after generation 4.

Generation 2 reaches host-daemon readiness at 18:59:36 UTC, opens the same-run
after-restart assertions, and completes terminal destroy before the next variant begins.
At 19:01:00 UTC the first actual Harness lease is Closed at version 6, epoch 7; its profile
is Available at version 3, epoch 6. Its generated-config/data-root ownership and physical
run root are absent. Persisted Harness project journal rows remain Open with Idle
coordinators, separately from the final Closed lease; no journal-closure claim is made.
Generation 3 is observed at 18:59:57 UTC for `hello-universe`, run
`run-3fcf16c002e28`: fresh machine identity `cf251fd0173744d79d28e0d1d4c557d3`,
provider directory inode 481001533, declared 6-CPU/10-GiB/80-GiB budget, and exact owned
data-root inode 481001489/mode 0700. Both staged-source scopes match at 19:00:07 UTC.
This guest starts with no project binary, images, or containers; its cold bootstrap is
complete by 19:15:19 UTC, with 152 core and 11 demo object files. Its explicit base pull
returns the same published CPU/arm64 digest, and its derived image passes the container
quality gate and exported-runtime/config/public-key/web-bundle verification by 19:27:41 UTC.
The independently observed image is
`sha256:0a5838e804c9ef9b5dfd335fabbdeeb186f58d984fddcdc3fab5fe4b97d1eedc`.
Current-visit guest provenance is observed at 19:15:31 UTC: Ubuntu 24.04.4 LTS,
aarch64 Linux 6.8.0-117-generic, GHC 9.12.4, Cabal 3.16.1.0, and Python 3.12.3.

Generation 3 reaches native host-daemon readiness at 19:32:13 UTC, with its Metal worker
observed at 19:32:17 UTC and all 12 pods Ready. During the second engine-owned same-run
destroy/recreate, the 19:33:49–19:34:00 UTC gap audit captures the exact marker at inode
481020405 and the expected bytes/SHA-256. These survive the old provider's removal and
the replacement's Stopped → Running transition before the fresh application exists.
Marker permissions change from 0644 to 0666; run-root inode 481001489 remains 0700.
The old daemon and worker are absent by 19:33:56 UTC. Generation 4 is observed at
19:34:11 UTC: fresh machine identity `77b0cf6eec8c4ae1be74f528cd20dc00`, provider
directory inode 481020640, and the declared 6-CPU/10-GiB/80-GiB budget. It retains the
exact same second-run root, lease/profile epoch 10, and matching staged source scopes
at 19:34:21 UTC. It executes the final cold rebuild and after-restart assertions.
Generation 4 completes its native build by 19:50:00 UTC, pulls the same published base,
and passes the container quality gate and exported-runtime/config/public-key/web-bundle
verification by 20:02:05 UTC. Its independently observed Linux/arm64 derived image is
`sha256:1faf1813adbe5ea66a55b6a1874f92916ae4ffdbf7e068a0f3721b4750cb6cc5`.
The retained marker still has inode 481020405 and the expected 27-byte content/hash before
the final application assertions.

The complete matrix exits 0 at 20:07:19.964 UTC in 8,280.90 seconds, reporting **10/10 passed**.
Both variants pass `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`,
and `durable-readback`, including both same-run assertion phases. All four fresh native
providers and their source/image identities are independently observed:

| Generation | Variant / run | Guest machine identity | Derived image SHA-256 |
|---|---|---|---|
| 1 | hello-world / `run-3f91a394f28d8` | `4b75e581ad5b42e1ac4cff747f75f799` | `5f26dabda263e1eb38e8c8041ea2ee244fb0522bd0b9943b59d9960f262093c1` |
| 2 | hello-world / `run-3f91a394f28d8` | `236d0aaf2f374bbfa09751e6d352f572` | `4cf11e4f0b16002c2d2996a0b87e376585f397d17145becce289ad22c025cfb7` |
| 3 | hello-universe / `run-3fcf16c002e28` | `cf251fd0173744d79d28e0d1d4c557d3` | `0a5838e804c9ef9b5dfd335fabbdeeb186f58d984fddcdc3fab5fe4b97d1eedc` |
| 4 | hello-universe / `run-3fcf16c002e28` | `77b0cf6eec8c4ae1be74f528cd20dc00` | `1faf1813adbe5ea66a55b6a1874f92916ae4ffdbf7e068a0f3721b4750cb6cc5` |

The final host daemon is Ready at 20:07:10 UTC. The independent terminal audit passes at
20:07:38 UTC: all three actual leases are Closed (Production version 5/epoch 3;
Harness version 6/epochs 7 and 11). Production's profile remains Consumed at version 2,
epoch 1; Harness profiles are Available at version 3, epochs 6 and 10. Production's
Closed journal/reverse-root and all retained terminal record hashes match the post-destroy
baseline. Both Harness journals persist as Open at version 1; all three coordinators are
Idle (Production sequence 22, Harness sequence 41 each). No project mode, config/data-root
ownership, generated sibling config, Lima VM/directory, daemon claim/witness, or native
owned process remains; `.test_data` exists and is empty.

The entire Production `.data` tree exactly retains its 40-entry, 10,535-byte fingerprint
`85f63dc8237b2d735ad25ca14596d11b30097554d7b52b26be64194120374441` and metadata.
The post-Production executable `dfbc5f5b798c54f32d3f46a55b91cd2c9d1146d06035fec711dad3649401ced2`,
all five identity artifacts, and operator test config retain their exact metadata and hashes.
The native post-matrix source measurement still matches all pre-gate scopes, including Phase 24's
29 roots/862 files at `0b27634921cf2e486ef70fcefcc27943206f30197760b685a60ec81d247f80e7`.
Ambient Colima profile/budget/configuration, Docker context, all 38 pre-live container identities,
all 11 image entries, and credential-configuration hashes are unchanged; Docker image listing
order differs, with no image-set change. All three owned observers stop with exit 0 at
20:08:08 UTC, and their exact PIDs are absent. The separately owned Linux static-gate
container is retained through final documentation validation, then removed at 20:19:05 UTC.
The native closing `DocValidatorSpec` command passes 11/11 in 3.56 seconds at
20:14:47 UTC (301.80 seconds including the refreshed dependency/project/test build),
before the next phase's separate live Colima gate starts.

**Earlier gate runs, retained as provenance.** The two runs below precede the 2026-10-20 run above and are
not the phase's covering evidence: the x86_64 run covers `2270a6319a8e…` and the Apple run covers
`82fe6ef5ab04…`, while the header row covers `0b27634921cf…`. Their narratives record what each run
observed on its own date.

The preceding x86_64 gate row retains its original commands and provenance:

- 2026-10-17 ; `hostbootstrap-cpu-gate-20261016`, x86_64 Ubuntu
24.04.5 LTS, Linux 6.8.0-147-generic, GHC 9.12.4, Cabal 3.16.1.0,
Poetry 2.5.1, Python 3.12.3, complete gate executed 2026-10-16–17 UTC ;
`cabal build all` and `cabal test all` from `core/`,
`cabal build all`, `cabal test all`, and `cabal test hostbootstrap-demo-test`
from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root,
plus repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo project init`,
`poetry run hostbootstrap run --project-root demo project up`,
`poetry run hostbootstrap run --project-root demo project down`,
`poetry run hostbootstrap run --project-root demo project destroy`,
`poetry run hostbootstrap run --project-root demo test init`, and
`poetry run hostbootstrap run --project-root demo test run all`
reporting `10/10 passed`, followed by terminal ownership,
Production-data preservation, ambient-state, and covered-source audits ;
pass ; covers 2270a6319a8e5bc12c64b9edf057f031f79ba673af2677a9cfcf001b3551d11b

The preceding native Apple run retains its actual commands and source provenance:

-  2026-10-16 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, Lima 2.1.2, Colima 0.10.3, GHC 9.12.4, Cabal 3.16.1.0,
Fourmolu 0.19.0.1, HLint 3.10, Python 3.14.3, Poetry 2.3.2 ;
`cabal build all` and `cabal test all --test-show-details=direct --test-options=--hide-successes`
from `core/`, `cabal build all --ghc-options=-Werror`, `cabal test all --ghc-options=-Werror`,
and `cabal test hostbootstrap-demo-test --test-show-details=direct --test-options=--hide-successes`
from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root, plus repository
Python-bootstrapper `poetry run hostbootstrap run --project-root demo project init`,
`poetry run hostbootstrap run --project-root demo project up`,
`poetry run hostbootstrap run --project-root demo project down`,
`poetry run hostbootstrap run --project-root demo project destroy`,
`poetry run hostbootstrap run --project-root demo test init`, and
`poetry run hostbootstrap run --project-root demo test run all` reporting `10/10 passed`
through the native Lima/aarch64 universal `linux-cpu` realization, followed by terminal ownership,
Production-data preservation, ambient-state, and source-digest audits ; pass ;
covers 82fe6ef5ab04aee2488bf374f13f178cac1f0f8df0c170ee802aea243adfb042

On 2026-10-16 the complete declared gate passed on `MacBookPro`, native arm64 macOS 26.6.2
(build 25G83), Apple M1 Max, 64 GiB memory, with the toolchain and commands in the preceding
preserved dated row.
The phase was reopened before the covered source edits; Sprint 24.49 retains its preceding Windows
pass, original source scope, and digest. That Apple run's 29-root, 862-file scope measures
`82fe6ef5ab04aee2488bf374f13f178cac1f0f8df0c170ee802aea243adfb042` before and after the live run.

The compatible publication preflight passes every Fourmolu 0.19.0.1 and HLint 3.10 root; focused
checks also pass both finalized Windows-only pragma guards. The demo source/app roots additionally
pass Fourmolu 0.21. The core build and full demo workspace build/test pass, including 159/159 demo
cases in 5.51 seconds and its core component. The separately declared demo test target passes
159/159 in 5.45 seconds. A final native `cabal test all` refresh against the settled source exits 0
with 2,552/2,552 in 453.84 seconds and the provider-live component's declared no-request
`Unsupported` result. Both Python host-static commands pass; the final runner passes 251/251 in
1.89 seconds. A separate coverage run passes 251/251 in 1.65 seconds with 100% over 1,413 statements.
`poetry run hostbootstrap doctor` reports `apple-silicon (arm64)` and passes its prerequisites.

The canonical CPU/arm64 base publication exits 0 at 15:14 UTC after source preflight, native build,
local-image consumer smoke, publication, explicit pull, and published-image consumer smoke.
Phase 23 records the dated publication. Production and all four Harness guests explicitly pull
`docker.io/tuee22/hostbootstrap@sha256:c5bedce2f8cc9bcdc82d46eedfda9bb10bbb2837b64d59258a777a18988590cf`.
The derived-image bootstrap verifies the exported runtime, configuration, public keys, and web bundle
before descent. The observed Lima guest is Ubuntu 24.04.4 LTS, aarch64 Linux 6.8.0-117-generic,
with Cabal 3.16.1.0; the native `vz` realization carries 6 CPUs, 10 GiB memory, and 80 GiB disk.
No architecture emulation or nested virtualization is used.

Production init exits 0 at 14:59 UTC. Its installed executable measures
`68c15238abe4700e7a270c1e4d5b424ee5ba3d2efd4fb0ffe6f5283460ee5abf` and its generated config
`6d5fdb277fbf7a775689f22686c987c5efa923a4611ce7b418d9b4ec9ca06990`.
Production up runs approximately 15:15–15:48 UTC and exits 0 with the web service and host daemon
Ready; the exposed web root independently returns HTTP 200. Its guest machine identity is
`b9fe9529e3fe44499db3586fab5ea88a`, and its derived image is
`sha256:d7b5986a56cbf99bc8b098ebefebe514070e0f458300e669b37168253d68d60b`.
Down exits 0 at 15:48 UTC. Destroy exits 0 at 15:49 UTC after restarting the stopped VM to release
retained children and deleting it. The read-only audit observes Production lease Closed epoch 3/
version 5, profile Consumed epoch 1/version 2, reverse-root Terminal Destroy version 6, and journal
Closed at transaction sequence 22/version 2. An initial audit-decoder assertion is resolved by
unwrapping the journal's nested transaction envelope; no stored state or source changes.

After verifying the generated Production config's regular-file identity and exact digest, only that
sibling config is removed through the prescribed operator step. Test init exits 0 and writes the
operator test config, measuring `8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
The complete matrix runs approximately 15:51–17:59 UTC (about 129 minutes), exits 0, and reports
`10/10 passed`. Each variant passes `pristine-bootstrap`, `web-build`, `e2e-tabs`,
`registry-persistence`, and `durable-readback`. The engine performs four fresh Lima bring-ups and
four terminal destroys, including one same-run recreation per variant. A separate read-only observer
captures these identities before automatic teardown and exits 0:

| Generation | Variant / run | Guest machine identity | Derived image SHA-256 |
|---|---|---|---|
| 1 | hello-world / `run-2b855a179ead0` | `90d244c12ff24ff496ad9419957f8b9f` | `183b4a3cf451d60c2b8e40be2ccd182c97e057e1ffdc1089740ffa9d5a36e03b` |
| 2 | hello-world / `run-2b855a179ead0` | `34a3b8414d6b4ab29821357252960c62` | `84ffdb54b49064ce44acc6f2e3a9361b3cdf441c9e3300ec4109d94939a4c1b8` |
| 3 | hello-universe / `run-2bbd549fc29c0` | `8d94d8f28325443ea634cc02b36dc305` | `ec32ccc193e55ca8f8a28308a3dc3a84c78eaf345b24523098c8a5006fbc798c` |
| 4 | hello-universe / `run-2bbd549fc29c0` | `f0b143a362b8495c8a40ad431fde4408` | `bb88b4bfbcfce681ff1df55d9f5e7eabcda5e493e7bfc75975070d19d9487767` |

The 18:00 UTC read-only terminal audit passes without discrepancies. Both Harness leases are
Closed at version 6, epochs 7 and 11; profiles are Available at version 3, epochs 6 and 10,
with forward lease version 4. Production closure records remain exactly unchanged. No ephemeral
mode/config/data-root ownership record, live demo daemon/worker, daemon protected owner, or
PID/ready/shutdown/output witness remains. Lima is empty, the generated Production sibling config
is absent, the operator test config is unchanged, and `.test_data` exists and is empty.

The complete retained Production `.data` tree matches its post-Production fingerprint exactly:
`4b1bb49a369f2ce3680822979fdbe2c1994b9a5e29763e6ab95fd11a5d0504b8`, 39 entries
(15 directories and 24 regular files), 10,508 file bytes, no symlinks, and unchanged root device
16777230/inode 470616174/mode 0755. Descriptor-relative no-follow streaming verifies the full tree.
The installed binary bytes/identity and all five 32-byte mode-0600 identity-file metadata remain
unchanged. The ambient Docker context, Colima profile listings/configuration hashes, and Docker
credential hash match the visit's initial snapshot. Unrelated workloads are left in place; their
container IDs are not claimed stable during concurrent external work. The separate arm64 Linux static
container remains temporarily for
final documentation validation and its own cleanup.

The runbook now states the combined pristine-visit Production-to-Harness sequence and the separate
native direct-Colima leg. No runtime contract changes. The unchanged-source Apple matrix also supplies
Phase 26's matrix leg; that phase separately owns Metal/direct-Colima acceptance and its 845-file digest.

On 2026-10-16–17 UTC, the then-current source passed the complete static gate, Production
lifecycle, and full Harness matrix on the independent x86_64 CPU gate host
`hostbootstrap-cpu-gate-20261016`, UUID `6c040aea-0554-4f14-ab67-30c27bbd18a1`,
provisioned through Incus on `matt-caledon-desktop`. The gate host runs Ubuntu 24.04.5 LTS,
Linux 6.8.0-147-generic, with 8 CPUs, 24 GiB memory, and a 250 GiB sparse root disk.
Nested AMD virtualization is enabled; the KVM API and VM-creation ioctl pass, NVIDIA markers
are absent, and the repository bootstrapper's `doctor` reports `linux-cpu (amd64)`.
Its own Incus project starts empty. The pre-existing stopped metal VM is preserved.

The corrected working-tree source and real checkout metadata are copied into `/root/hostbootstrap`
without build state, caches, installed identities, or credentials. GHC 9.12.4, Cabal 3.16.1.0,
Poetry 2.5.1, and Python 3.12.3 drive the run. Independent initial metal and guest measurements
agree on the 29-root, 862-file scope:
`2270a6319a8e5bc12c64b9edf057f031f79ba673af2677a9cfcf001b3551d11b`.
The complete static gate starts at 2026-10-16 20:09:04 UTC after the pristine-state audit.
Its actual command results are:

- From `core/`, `cabal build all` passes its cold build in 1,085.23 seconds, and
  `cabal test all` passes 2,552/2,552 in 191.17 seconds (354.15 seconds including the test build).
- From `demo/`, `cabal build all` passes in 15.32 seconds,
  `cabal test hostbootstrap-demo-test` passes 161/161 in 1.82 seconds, and canonical
  `cabal test all` exits 0 in 353.16 seconds, including 2,552/2,552 core cases in 201.73 seconds.
- From the repository root, `poetry run python -m hostbootstrap.check_code` passes, and
  `poetry run python -m hostbootstrap.test_all` passes 251/251 in 2.30 seconds.

Both provider-live components report their declared no-request disposition; these are not live
provider acceptance results. The demo static leg starts at 20:33:41 UTC after the Production
bootstrap releases its Cabal build tree. The external
`/root/.config/hostbootstrap-phase24/cabal.config` preserves baseline settings and selects only
the existing `/root/hostbootstrap/demo/.build/cabal-store`, avoiding another cold dependency
build without changing source or solver inputs.

All live commands use this checkout's repository Python bootstrapper,
`poetry run hostbootstrap run --project-root demo`. Production `project init` exits 0 in
1,308.36 seconds. `project up` starts at 2026-10-16 20:32:56 UTC and exits 0 in 3,325.49 seconds.
Its native inner Incus provider has 6 CPUs, 10 GiB memory, 80 GiB storage, and UUID
`8e09d5e3-10ba-4745-ae9e-31972e25f3d1`. The generated config and installed binary hashes,
and all five 32-byte, mode-0600 identity-file metadata, are captured without reading key bytes.
Production and all four Harness generations anonymously pull the published CPU/amd64 base,
`sha256:64ccb7f28c96c8c4810bae44719118bf49fbed4700f93919d4d5b06cb22a36d8`, matching
Phase 23's published evidence. Base inputs remain unchanged. Production's container quality gate
and exported-runtime verification pass at 21:18:37 UTC, producing derived image
`sha256:37d4f8220e4fdf9ada80d8d8a0f3b5d8a142775bdfbd5f3a960bebbf9ad8a6b4`.

The independent 21:28:37 UTC application check verifies the 182-byte HTML, 102,333-byte bundle,
fitting 6-CPU/10-GiB/80-GiB budget, and actual accelerator result `3.75` on the `linux-cpu`
artifact `1cde4043891ef815`. Marker POST and GET both return `hostbootstrap-destroy-up-v1`;
the canonical outer `.data/web/marker` holds the same 27 bytes, SHA256
`05932ad6080575c3081d3870d02780bd1e2750c039f2e4cee37a69de1eeb1c21`.
Canonical `project down` exits 0 in 40.97 seconds and `project destroy` in 40.50 seconds.
The 21:31:21 UTC Production audit finds the inner provider absent, the actual lease Closed at
version 5, epoch 3, its profile Consumed at version 2, epoch 1, and no mode/config/data-root
ownership or host-daemon/process witness. The journal is Closed at version 2, transaction 19;
the reverse-root record is Terminal Destroy at version 6, target 3. Its retained admission
successor is Bound at version 4, epoch 3, distinct from the actual final Closed lease.
The binary and all five identity-file metadata remain unchanged. The retained `.data` tree has
44 entries (17 directories and 27 regular files), 10,514 file bytes, and streaming no-follow
fingerprint `917683fa25ef40887e5e54844e01841ba88812ed515b17c03917c1252ead65d0`.
The marker retains its bytes, hash, inode, mode, and owner through both reversals.

After verifying and removing only the generated Production sibling config, canonical `test init`
exits 0 in 3.51 seconds. The 236-byte regular operator test config measures
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
The complete canonical `test run all` starts at 2026-10-16 21:31:59 UTC, exits 0 at approximately
2026-10-17 01:08 UTC after 12,968.49 seconds, and reports `10/10 passed`. Both variants pass
`pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence`, and `durable-readback`.
Each variant retains its exact run/config across its engine-owned destroy/recreate and completes
both assertion phases. All four fresh providers are independently observed; each passes its native
bootstrap, container quality gate, and exported-runtime verification:

| Generation | Variant / run | Provider UUID | Guest machine identity | Derived image SHA-256 |
|---|---|---|---|---|
| 1 | hello-world / `run-5d21ca81fe0` | `6c76d09d-36db-4626-bd25-0c0c8829c179` | `6c76d09d36db4626bd250c0c8829c179` | `f95b9fb48cefe7711021b20ae1c5cf99c12ceef028fcd822ba3ae3b8db76c2be` |
| 2 | hello-world / `run-5d21ca81fe0` | `9dcf0c20-b3d1-4b8d-87ed-14e496d58832` | `9dcf0c20b3d14b8d87ed14e496d58832` | `b6102824d379204179e1a46f0522ae135c3f497959d7b89aefa23364494f091f` |
| 3 | hello-universe / `run-bb655a33e1c` | `5b2686ce-396c-4634-bc07-0a3441682758` | `5b2686ce396c4634bc070a3441682758` | `7d4f288c6153cfe531b88942fb28d14e0f0d39799690f11a5bf8148ab0c440a2` |
| 4 | hello-universe / `run-bb655a33e1c` | `a1add52f-8114-438c-b8d7-e94771625ff8` | `a1add52f8114438cb8d7e94771625ff8` | `f804ef08f15598c148f6dc181846e1ea6ee6dc358216e9ee923298522bbedaa4` |

The generation-2 provider is created at 2026-10-16 22:25:52 UTC. At 22:27:18 UTC,
before its application build, descriptor-relative no-follow traversal independently reads the
exact outer `.test_data/run-5d21ca81fe0/web/marker`: the expected 27 regular-file bytes and SHA256
`05932ad6080575c3081d3870d02780bd1e2750c039f2e4cee37a69de1eeb1c21`, device 2050/inode
2813235, mode 0666, uid/gid 0, and one link. Identity/content metadata is stable through the read;
read-atime is excluded. The bytes remain present after the first provider's destruction and before
the recreated application can write. Generation 2 reaches actual web readiness at 23:19:45 UTC
and CPU-daemon readiness at 23:19:51 UTC, then completes after-restart assertions and terminal destroy.

Generation 3 is created at 2026-10-16 23:20:04 UTC, and generation 4 at 2026-10-17 00:13:59 UTC.
At 00:14:02 UTC, before the recreated application can start, the exact outer
`.test_data/run-bb655a33e1c/web/marker` independently holds the same expected bytes and SHA256.
Descriptor-relative no-follow traversal confirms a regular file, device 2050/inode 2813235,
mode 0666, uid/gid 0, one link, and stable content/identity metadata through the read.
The four derived images are independently observed at 2026-10-16 22:15:46 and 23:10:14 UTC,
and 2026-10-17 00:03:47 and 00:58:10 UTC, respectively.

Generation 4 reaches web readiness at 2026-10-17 01:07:53.326 UTC and CPU-daemon readiness
at 01:07:58.274 UTC, with `DaemonConnected` and the `linux-cpu` artifact `1cde4043891ef815`.
Its after-restart assertions and terminal destroy complete before the final matrix report.

The independent terminal audit passes at 2026-10-17 01:08:55.705694 UTC. The two actual Harness
leases are Closed at version 6, epochs 7 and 11; their profiles are Available at version 3,
epochs 6 and 10, with forward lease version 4. No project mode, generated-config ownership,
data-root ownership, generated sibling config, provider VM, daemon directory/owner/witness,
or live project process remains. `.test_data` exists and is empty. The operator test config's
content and metadata remain unchanged, with its original SHA256
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`.
Both retained Harness project journals are Open at version 1, transaction 1, as the declared
source semantics permit: `finalizeHarnessClose` closes the actual run lease and then releases
the exact mode epoch. These journal rows are recorded separately from the final Closed leases.

The complete retained Production `.data` tree exactly matches its post-Production no-follow
fingerprint `917683fa25ef40887e5e54844e01841ba88812ed515b17c03917c1252ead65d0`:
44 entries, 17 directories, 27 regular files, and 10,514 file bytes. The Production lease
Closed at version 5, epoch 3, profile Consumed at version 2, epoch 1, journal Closed at
version 2, transaction 19, and reverse-root Terminal Destroy at version 6, target 3 retain
their exact recorded byte hashes. The installed binary retains its file identity and SHA256
`d3a1b5fc390411f7771d9e74da0be3ebab9159b3ce7371f6069c630056c4bdeb`;
all five 32-byte, mode-0600 identity-file metadata remain unchanged.

The final metal and guest measurements agree over all 29 roots and 862 files at
`2270a6319a8e5bc12c64b9edf057f031f79ba673af2677a9cfcf001b3551d11b`, matching the
pre-gate source. The 01:09:22 UTC native ambient-state audit passes: the pre-existing stopped
Incus VM is unchanged, Docker reports no containers, no compute GPU process remains, and the
same Xorg PID 1734 and GNOME PID 1886 remain.

After the final seven-file documentation sync, the closure `DocValidatorSpec` check passes
11/11 natively in 3.66 seconds and 11/11 on the gate host in 3.89 seconds. All five guest
phase covers digests still match after that sync. The independent observers stop cleanly at
01:10:25 UTC, with an empty inner provider inventory.

At 01:11:38 UTC, the separately owned development gate host is deleted after re-verifying its
exact UUID. The 01:11:55 UTC cleanup audit confirms that exactly its two IP-scoped forwarding
rules are removed and `DOCKER-USER` has no remaining rule. The only metal Incus instance is the
pre-existing stopped `hostbootstrap-demo-vm`, unchanged at UUID
`a62c4700-1bd7-45a1-9497-4b165a60ee91`. Docker and GPU-compute inventories remain empty,
the same Xorg/GNOME PIDs remain, and the original metal GHC 9.14.1 default is restored.
The post-cleanup 29-root, 862-file source measurement still matches
`2270a6319a8e5bc12c64b9edf057f031f79ba673af2677a9cfcf001b3551d11b`.

#### Remaining Work

None.

### Sprint 24.51: The web ingress, HTTP routes, and service ports hold their stated refusals [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Web/Server.hs`, `demo/src/HostBootstrapDemo/Web/Api.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `demo/test/WebServerSpec.hs`, `demo/test/ConfigSpec.hs`,
`demo/web/src/Main.purs`, `demo/playwright/tests/browser.spec.ts`
**Production modules**: `HostBootstrapDemo.Web.Server`, `HostBootstrapDemo.Web.Api`, `HostBootstrapDemo.Config`
(3; cap 3)
**Sprint budget**: no new named contract beyond the two port-role newtypes; at most 400 production Haskell lines.
Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/accelerator_daemon.md`, `documents/engineering/derived_dockerfile.md`

#### Objective

The web service's daemon ingress and HTTP routes refuse every input their contract names, under behavioural
test. The two listener ports are distinct role types over the core `HostBootstrap.Network` `Port`.

#### Deliverables

- `acceleratorDaemonServer` rejects any upgrade carrying an `Origin` header and any path other than
  `/api/accelerator/daemon`.
- `responseFromDaemon` and `dispatchToPeer` turn a mis-correlated response, an undecodable frame, an echoed
  request, a daemon failure, a disconnect while waiting, and a dispatch timeout into 503s.
- `registerPeer` replaces a prior daemon; `clearPeerIfCurrent` clears the hub only for the current peer.
- `parseAcceleratorAddRequest` decodes `requestId` as UTF-8 (`decodeUtf8'`) and refuses invalid UTF-8. It refuses
  NaN, infinite, and overflowing `left`/`right` with `acceleratorBadRequest`, and `/api/accelerator/add` answers
  400 for missing or non-numeric parameters.
- `WebServiceConfig` holds `PublicPort` and `AcceleratorPort` newtypes over the core `HostBootstrap.Network`
  `Port`. The demo `Port`/`mkPort` and `validateServiceType`'s `validPort` range branches are gone, so swapping
  the two listeners is a type error and the only remaining role-parameter refusal is the distinctness check.
- `Web.Api`'s Haddock says `budgetView` is a fixed illustrative mirror (`demoBudget = Budget 6 10 80`) computed
  by the compatibility `fitsBudget`, not the bring-up cordon's verdict.
- The SPA comment, the Playwright test name, and the docs name four tabs: Overview / Budget / Status /
  Accelerator.

#### Validation

On 2026-12-04 `cabal test all -w ghc-9.12.4` from `demo/` passed 205 of 205 and the documentation check passed. The cases:
`demo/test/WebServerSpec.hs` asserts the daemon ingress rejects a browser `Origin` and a foreign path with no peer registered; that a
mis-correlated result, garbage bytes, an echoed request, a daemon failure and a close before replying each answer 503 with their reason in
the body; that a second daemon replaces the first without the first's close clearing the hub; and that `parseAcceleratorAddRequest`
refuses missing, non-numeric, `NaN`, overflowing and infinite numbers and invalid UTF-8 ids. `demo/test/ConfigSpec.hs` asserts the exact
distinct-port refusal, the 0 and 70000 decode refusals, and the port and timeout boundaries. `PublicPort` and `AcceleratorPort` wrap core's
`HostBootstrap.Network.Port` (the demo `Port` and `mkPort` are deleted), are decoded through `portFromNatural`, and `runLinkedListeners`
takes them, so swapping the two listeners is a type error. The `Api.hs` Haddocks, the SPA comment and the Playwright test name say what they
do.

#### Remaining Work

None.


### Sprint 24.52: The demo's guest probes and case assertions carry no interpreter text [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. Split by call-site group
(case assertions; VM readiness and share probes) if the estimate exceeds the cap.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Every probe the demo runs in a guest or cluster frame for readiness or for a case assertion is a described
argument vector run through the one interpreter, or a lifted typed binary operation, with every comparison done
in Haskell. Under the plan standards' interpreter-text rule, the only irreducible interpreter residue is the
core guest-bootstrap module. Sprint 24.53 owns the image-build, image-verification, and published-base pull
paths. The Windows host-daemon lifecycle, the whole-module absence guard and the deletion of the core PowerShell
quoter can be built and run only on Windows, so they belong to the
[Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), in its
[Sprint 28.12](phase-28-windows-and-wsl2-substrate.md#sprint-2812-the-windows-host-daemon-runs-through-the-sealed-detached-launch-planned)
and its
[Sprint 28.13](phase-28-windows-and-wsl2-substrate.md#sprint-2813-the-demo-module-hands-no-interpreter-an-argument-vector-and-core-carries-no-powershell-quoter-planned).

#### Deliverables

- The case assertions run their probes as direct argument vectors through `liftLeaf`, with no
  `RawCmd "bash" ["-lc", ...]`: `assertE2EInVM` (Playwright through `docker run --workdir ... playwright test`,
  Commands.hs near 3863-3874), `assertRegistrySurvivesRestart` (near 3937-3948), and `assertDurableReadback`
  (near 3974-4020).
- The durable-share identity probe (near 4277-4299, which crosses `wsl -d <distro> -- bash -lc` on Windows)
  runs single-command typed leaves and compares device, inode, and target in Haskell.
- The VM readiness and share probes take an argv through the provider guest route rather than a `bash -lc`
  script: `awaitDurableShareMounted`, `captureInVMStdout`, `waitVMNetwork`, `waitDockerReady`,
  `runInDemoVMStdin`, `streamVMConfig`, and the `runInDemoVM` callers that pass shell text.
- demoGuestShellArgs is replaced by an argv-taking guest route for these callers.
- The pristine-bootstrap install-Docker step is a pure function of `ProviderKind` returning its command list.
  Only `ProviderWsl2` installs `demo/docker/wsl2-daemon.json` as `/etc/docker/daemon.json` and then requires
  `docker info --format {{.Driver}}` to report `overlay2`. Every other provider keeps
  `systemctl enable --now docker`. The overlay2 verdict is a pure function of the probe output.

#### Validation

`CommandsSpec` argv-shape cases for each rewritten call site, and the install-Docker and overlay2 cases, exist and
pass in `cabal test hostbootstrap-demo-test` from `demo/`, followed by the demo host-static gate. The live `10/10` matrix confirms
the assertions on the next acceptance run.

**2026-12-08 — guest probes, helpers, and the share identity probe are argument vectors.** `demo/src/HostBootstrapDemo/Commands.hs`
no longer carries `bash -lc` text, demoGuestShellArgs, or `shellQuoteArg`: the guest route is `demoGuestArgv`, which
takes one argument vector, and `runInDemoVM`, `runInDemoVMStdin`, `captureInVMStdout`, and `guestStep` take argv (or a list
of argv) instead of script text. The durable-share identity probe is the leaves `shareReadinessLeaves` (`test -d`, `test -w`,
and `cp` of the host's nonce file to the return file) plus `shareFilesystemArgs` with the Incus `virtiofs` verdict
`shareFilesystemVerdict` compared in Haskell, and `awaitDurableShareMounted` still reads the nonce back on the host; the
probe proves the same mount by nonce rather than by device and inode coordinates. `waitVMNetwork` runs
`networkCloudInitArgs` best effort and then `networkDnsArgs`; `waitDockerReady` polls `dockerInfoArgs`;
`streamVMConfig` and `mintVmProviderWitness` run `vmConfigDeliverySteps` and `vmProviderWitnessSteps` (each step an argv
with its own stdin, written through `tee`, output discarded in Haskell); `stageSourceTarball` runs
`vmSourceExtractCommands` and checks `vmSourceCompletenessArgs` in Haskell; the key install runs `vmKeyInstallCommands`;
`installDockerCommands` is now `[[String]]` (`sudo env DEBIAN_FRONTEND=noninteractive apt-get ...`, and the socket ACL
for the guest user observed through `id -un`) and installDockerCommand is deleted; `guestShareRestoreCommand` is an argv;
the VM build lane's `vmBuildRun`, `vmBuildContextCommands`, and `vmBuilderContextCommands` are argv; the builder digest is
read from `sha256sum` output by `sha256sumDigest`; `e2eDockerArgs` runs `--workdir /workspace/demo/playwright --entrypoint
playwright ... test` with no `sh -lc`. `cabal test hostbootstrap-demo-test` from `demo/` passed 294/294, including the new
`CommandsSpec` cases `the share readiness leaves are asserted per provider`, `the guest probes and helpers hand the route one
argument vector each`, and `the demo hands no interpreter text to any guest route` (a source guard on `"bash"`, `"-lc"`,
demoGuestShellArgs, `shellQuoteArg`), with the VM-build cleanup case rewritten over argv. The live `10/10` matrix and the
complete host static gate (the `core/` Cabal leg was not run in this session) belong to the next acceptance run; that the guest
route resolves each new leaf (`cp`, `findmnt`, `tee`, `sudo env`, `docker` on the PATH of a login-less guest session) is
unverified here.

**2026-12-04 — install-Docker, overlay2 verdict, and assertion argv landed.** `installDockerCommands` is a pure function of `ProviderKind` (WSL2 installs `wsl2-daemon.json` and restarts Docker; Incus and Lima keep `systemctl enable --now docker`; the socket ACL is common), installDockerCommand joins it for the guest step, and `wsl2ImageStoreVerdict` is a pure overlay2 verdict, each asserted in `CommandsSpec`. `assertE2EInVM` and `assertRegistrySurvivesRestart` now run `RawCmd "docker"` argument vectors built by the pure `e2eDockerArgs`, `registryRestartArgs` and `registryRolloutArgs` (suite 201 of 201); that the guest route resolves `docker` for a `RawCmd` is unverified here and rests on the live VM leg. `assertDurableReadback` runs `durableReadbackProbes phase` leaves (a POST in `BeforeRestart` only, one GET, a `cat` of the durable marker) and compares the marker in Haskell, with each diagnostic a labelled leaf; the `CommandsSpec` case now asserts the argv per phase (suite 201 of 201). Still owed from this sprint: the identity probe leaves, and the guest probe helpers above, which change how commands reach a real guest and need the live VM leg.

#### Remaining Work

None.

### Sprint 24.53: The demo's image builds and published-base pull carry no interpreter text [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. Split by call-site group
(image build and verification; published-base resolution) if the estimate exceeds the cap.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`, `documents/engineering/registry_credentials.md`

#### Objective

The demo's build #3, image verification, image-archive probe, and published-base pull carry no shell text.
Credential forwarding is not this sprint's: Sprint 21.10 of the
[composition and network phase](phase-21-composition-and-network-algebra.md) deletes dockerAuthStdinWrapper
from `HostBootstrap.Registry` and moves `buildProjectImage` and `resolvePublishedBaseInVM` onto the binary's
typed forwarding operation, which reads the opaque `registryConfigPayload` on stdin and exposes it as
`HOSTBOOTSTRAP_REGISTRY_AUTH` to its Docker child only. No `docker login` runs, so no credential is written to the
guest's persistent `~/.docker/config.json`. This sprint removes the `bash -lc`, `/bin/sh -ec`, `cd ... &&`, and
`>/dev/null` text that remains at these call sites after Sprint 21.10. Each Docker invocation becomes one
argument vector. The vector goes to that typed operation when a `RegistryAuth` is present, and to Sprint 24.52's
argv-taking provider guest route when the pull is anonymous.

#### Deliverables

- Build #3 is one argv built by the pure exported `projectImageBuildArgv :: FilePath -> [String] -> [String]`
  from the guest build context and `dockerBuildArgsWithVerificationKey`'s arguments. The `-f` Dockerfile path and
  the positional context are rooted at the guest build context, so no `cd` precedes it. runBuildImageReporting
  takes that argv instead of a script and keeps its captured-output-on-failure reporting.
- The published-base pull is the argv `["docker", "pull", tag]` from the pure exported `publishedBasePullArgv`.
  `resolvePublishedBaseInVM`'s retry loop and its `RepoDigests` digest pin are unchanged.
- Image verification runs no entrypoint override. Both `verifyVmProjectImage` and `verifyDirectProjectImage` run
  `docker run --rm --entrypoint stat <image> --format=%s\t%n <path>...`, an argv from the pure exported
  `exportedProjectImageStatArgv`, over the five paths exportedProjectImageProbe names today. The pure
  exported `exportedProjectImageVerdict :: String -> Either String ()` requires each path to be present and
  non-empty, and the two `.pub` keys to be exactly 32 bytes. Each refusal names the failing path. The `--help`
  check is the argv `docker run --rm <image> --help`, with its stdout discarded in Haskell rather than by
  redirection.
- `probeVmProjectImageArchive` runs `docker save --output /var/tmp/hostbootstrap-demo-image-probe.tar <image>`
  and then `rm -f` on that path, both as argv through the guest route, with no `> /dev/null`.
  exportedProjectImageProbe is deleted.

#### Validation

The sprint closes when these cases exist and pass in `cabal test hostbootstrap-demo-test` from `demo/`,
followed by the demo host-static gate:

- `projectImageBuildArgv` returns an exact golden argv for a fixture context. The argv has no `cd`, `&&`, or
  `bash` element, its `-f` operand and last element are both under the fixture context, and `--no-cache` and the
  secret arguments sit before the context.
- `publishedBasePullArgv`, `exportedProjectImageStatArgv`, and the archive-probe argv each return an exact
  golden argv.
- For a `RegistryAuth` fixture built with `dockerHubAuthFromConfig`, the build and pull argv handed to Sprint
  21.10's typed forwarding operation contains no element equal to or containing that fixture's
  `registryConfigPayload`. The payload reaches the operation only as its stdin input.
- `exportedProjectImageVerdict` admits a fixture `stat` output with five non-empty paths and two 32-byte keys.
  It refuses a missing path, a zero-length binary, and a 31-byte key, each by name.

The live `10/10` matrix confirms the build paths on the next acceptance run.

**2026-12-08 — build, pull, verification, and archive probe are argument vectors.** In
`demo/src/HostBootstrapDemo/Commands.hs`, build #3 and the published-base pull were already typed operations after
Sprint 21.10 (buildImageScript and runBuildImageReporting no longer exist; `buildProjectImage` is the reporter), so this
change adds the pure operand builders and routes by credential: `projectImageBuildArgv` (taking the guest build context, the
base arguments, and the secret arguments, and returning the operands after the `build` verb, rooted at the context with no
`cd`) and `publishedBasePullArgv` (`["docker", "pull", tag]`), consumed by `dockerInGuest`, which hands an authenticated run to
the core `registryDockerInVM` forwarding operation (payload on stdin only) and an anonymous run to the argv guest route.
exportedProjectImageProbe is deleted: `verifyVmProjectImage` and `verifyDirectProjectImage` run
`exportedProjectImageStatArgv` (`docker run --rm --entrypoint stat <image> --format=%s\t%n <five paths>`) and decide with
`exportedProjectImageVerdict` in Haskell, and the `--help` check is `exportedProjectImageHelpArgv` with its output discarded in
Haskell. `probeVmProjectImageArchive` runs `projectImageArchiveProbeArgv` (`docker save --output
/var/tmp/hostbootstrap-demo-image-probe.tar <image>`, then `rm -f` on it) with no redirection, and
`discardCorruptWslProjectImages` checks `docker ps -aq` in Haskell and runs `discardCorruptImageCommands`.
`cabal test hostbootstrap-demo-test` from `demo/` passed 294/294, including the new `CommandsSpec` cases `build #3 and the
published-base pull are argument vectors rooted at the guest build context` (exact golden argv, no `cd`/`&&`/`bash` element,
`--no-cache` and the secrets before the context, no element containing a `dockerHubAuthFromConfig` fixture's
`registryConfigPayload`), `the exported image probes are stat and help argument vectors with no entrypoint shell`, and `the
exported image verdict names the path it refuses` (admits the fixture; refuses a missing path, a zero-length binary, a 31-byte
and a 33-byte key, each by name). `documents/engineering/wsl2.md` now describes the archive probe's temporary guest file. The
live `10/10` matrix and the complete host static gate (the `core/` Cabal leg was not run in this session) belong to the next
acceptance run.

#### Remaining Work

None.

### Sprint 24.54: The demo registry path is plan-derived, scoped, and tested [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/test/CommandsSpec.hs`, `core/hostbootstrap-core/src/HostBootstrap/RegistryPlan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Readiness.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config` (2; cap 3)
**Sprint budget**: no new named contract; at most 300 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Every registry and object-store address and NodePort the demo renders comes from one source. Store credentials
reach only the `mc` invocation that needs them. Push diagnostics address the plan-owned cluster. The blob-route
canary and the pure push and blob-route classifiers are tested as their Haddocks say.

#### Deliverables

- `registryConfigYaml` renders its S3 store address through core's `renderStorageStoreEndpoint` (Sprint 21.2),
  so `regionendpoint` is `endpointAuthority (registryPlanStore plan)`. `objectStoreClusterEndpoint` is a
  projection of `registryPlanStore` of the demo registry plan, and the duplicate
  `"object-store.default.svc:9000"` literal is deleted. Its Haddock ("a projection of the plan's store
  endpoint, never assembled separately") is then true.
- The semantic exposure targets in `Config.hs` (`("registry", 30500)`, `("object-store", 30900)`) and the
  registry and object-store Services read `registryNodePort` and `objectStoreNodePort` from one shared
  definition, so the Haddock's "the Service and semantic exposure intent both derive from it" holds.
- `ensureRegistryBucket` passes `MC_HOST_local` only to the `mc mb` run through a per-command environment
  overlay, with no process-wide `setEnv`; if the interpreter has no overlay, the setting is bracketed with
  `unsetEnv` in `finally`.
- `dumpPushDiagnostics` takes the cluster kubeconfig (`demoClusterKubeconfigPath`) from `pushImageAction` and
  builds every argv with `kubectlWith kubeconfig`; otherwise the `TEMP DIAGNOSTIC` block is deleted.
- `isTransientPushError` is exported and tested; parseBlobRouteAnswer is tested; `pushImageBlob`'s Haddock
  describes the policy-bounded poll and its `PollTimeout` rendering, with no final `runOrDie`.
- The canary blob is the one-byte blob `"a"`: `canaryBlobDigest`'s Haddock says so, and a test pins
  `canaryBlobDigest == sha256(canaryBlobPayload)`.
- `awaitBlobRoute` reads the HTTP status line of the `-D -` headers in its open and patch steps and treats 5xx
  as `NotReady`; a commit failure restarts from a fresh session rather than re-PUTting a consumed session URL,
  and the digest query joins with `?` or `&` according to whether the `Location` already carries a query.
- The readiness comments at Commands.hs near 1877-1896, 1980-1982, 2069-2073, and 2287-2288 call `ObservedReady`
  tags non-authorizing observations and drop the "type error" claims. Sprint 24.70 moves the image build and push
  steps onto plan-indexed `Ready`.

#### Validation

On 2026-12-04 `cabal test all -w ghc-9.12.4` from `demo/` passed 198 of 198, and the documentation check passed. The cases in
`demo/test/CommandsSpec.hs`: `isTransientPushError` retries every marker and refuses `unauthorized`, `denied` and the empty string;
`canaryBlobDigest` equals `sha256:` plus the SHA-256 of `canaryBlobPayload`; the semantic exposure targets read `registryNodePort`
and `objectStoreNodePort` (30500 and 30900) from `demo/src/HostBootstrapDemo/Config.hs` with no repeated literal; the bucket
credential is set and unset inside `ensureRegistryBucket`; every `pushDiagnosticProbes` argv starts with `--kubeconfig`; the
registry config's store address comes from `renderStorageStoreEndpoint plan` with no literal; `responseStatus` reads the final status
of a header dump (a 5xx is `NotReady` in the open and patch steps); and `withDigestQuery` joins with `?` or `&`. The blob-route
answer parsing the sprint called parseBlobRouteAnswer is `blobRouteObservation`, whose cases live in
`core/hostbootstrap-core/test/RegistryPlanSpec.hs`. The commit-restart loop runs through live `curl`, so it is covered by the live
demo leg rather than a unit case.

On 2026-12-15 `cabal test --offline hostbootstrap-demo-test` from `demo/` passed 350 of 350 cases in 27.21 seconds under `-Werror` in a lane copy of the tree. The case "the object-store authority is minted once and the plan and the announced authority both read that mint" scans every Haskell source under `demo/src` and requires the literal `"object-store.default.svc:9000"` on exactly one line, in the mint `demoObjectStoreEndpoint`; requires `registryPlanFromExposure`, the producer `deploy-registry` and `push-image` build every plan through, and `objectStoreClusterEndpoint`, the authority `deploy-object-store` announces, to read that mint and to carry no `clusterOnlyEndpoint` call of their own; and pins `endpointAuthority demoObjectStoreEndpoint` to `objectStoreClusterEndpoint`. The sprint asked for the announced authority to be derived from the registry plan itself, which the step that announces it cannot do: `deploy-object-store` runs before the registry Service exists, so no registry exposure and therefore no plan is in scope there, and the exposure a plan is built from is sealed, so the demo suite cannot forge one. Both producers therefore read the one value every plan's store is built from; the plan producer is checked at its source and the announced authority by value. Three scratch mutants of a lane copy of `Commands.hs` each died at that case: a second `clusterOnlyEndpoint` mint in `objectStoreClusterEndpoint` (two source lines carried the literal), the one mint's authority changed to port 9001 (no line carried the pinned literal, and the existing pin of `objectStoreClusterEndpoint` failed as well), and a registry plan producer assembling its own store (the producer no longer read the mint). The lane copy was restored byte for byte afterwards.

#### Remaining Work

None.

### Sprint 24.55: The accelerator runtime suites fail on the regressions they name [Done]

**Status**: Done
**Implementation**: `demo/test/AcceleratorRuntimeSpec.hs`, `demo/test/AcceleratorSpec.hs`,
`demo/src/HostBootstrapDemo/Accelerator.hs`
**Production modules**: none, unless a test seam requires an export (at most 40 lines)
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Each accelerator protocol, correlation, worker, and source case fails when the behaviour its name promises
regresses.

#### Deliverables

- The Float32 case decodes hand-built CBOR bytes carrying the double `16777217.0` and asserts the decoded
  `Float` is `16777216`; the supervisor case named `supervisor arithmetic has Float32 rounding semantics` is
  renamed to the pass-through of the worker value it checks, and the Float32 property rests on the real worker
  case.
- The correlation cases accept a matching-id `AcceleratorFailed` response, reject a mismatched-id
  `AcceleratorSucceeded` response, and assert the `request-id mismatch: expected req-1, got req-2` text.
- The `production WebSocket transport consumes its shutdown check` case, which only reads back the field it was
  given, is deleted; the live transport case in `WebServerSpec` covers the production path.
- The real worker build-and-run case fails when `detect` returns `Left`; for a missing lane or toolchain it
  reports a named `Unsupported` outcome, never a silent pass (testing.md: no case is skipped).
- The real worker case builds into a fresh `withSystemTempDirectory`, so `buildWorkerAtomically` runs every time.
- Every `runDaemonClientLoop` case is wrapped in `System.Timeout.timeout` and fails on expiry.
- `AcceleratorSpec` asserts the `CUDA_CHECK` failing branch (`if (status != cudaSuccess)` followed by
  `return 5;`).
- `AcceleratorSpec` pins a golden `stableSourceHash` and asserts that the C++, CUDA, and Swift source hashes are
  pairwise distinct.

#### Validation

The cases above exist and pass in `cabal test hostbootstrap-demo-test` from `demo/`, then the demo host-static
gate.

#### Progress

On 2026-12-04 the accelerator suites carry these deliverables, and the demo suite passed (188 of 188): the Float32 case decodes
hand-built CBOR bytes holding the double `16777217.0` and asserts `16777216`; the supervisor case is renamed to the
pass-through it checks; the correlation cases accept a matching-id `AcceleratorFailed`, reject a mismatched-id
`AcceleratorSucceeded` and assert the full mismatch text; the shutdown-field read-back case is deleted; every
`runDaemonClientLoop` case runs under `runLoopWithin`'s 10 s `timeout`; the real worker case fails when `detect` returns `Left`
and builds into a fresh temporary root it removes; `AcceleratorSpec` asserts the `CUDA_CHECK` failing branch, pins the
FNV-1a rendering of `"hostbootstrap"` (checked against an independent computation) and asserts the C++, CUDA and Swift
source hashes are pairwise distinct.

Completed 2026-12-04: a host that cannot build the lane the real worker case selected now reports `Unsupported: <lane and
toolchain>` on standard output through `reportUnsupported` instead of passing silently, and the case still passes there; the
decision, taken here because this host has no `nvcc`, is that an unmet toolchain prerequisite is a named visible outcome and not a
failure of the suite, while detection failure remains a failure. Accepting a lane's run still requires a host carrying its
compiler, where the case builds and runs the worker.

#### Remaining Work

None.

### Sprint 24.56: The web server suite fails on the regressions it names [Done]

**Status**: Done
**Implementation**: `demo/test/WebServerSpec.hs`, `demo/test/Spec.hs`,
`demo/src/HostBootstrapDemo/Web/Server.hs`
**Production modules**: none, unless a test seam requires an event-counter export (at most 40 lines)
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Each web-server case fails, with a message naming the defect, when the behaviour its name promises regresses,
and no regression can hang the suite instead of failing it.

#### Deliverables

- The idle-past-timeout case counts `DaemonConnected` events: exactly one, and no `DaemonDisconnected`, across
  the idle window, with a nonzero reconnect delay longer than the window.
- The linked-listener bind-failure case asserts `isAlreadyInUseError`, and that a connect to the public
  listener's port is refused after return.
- The busy-path dispatch is wrapped in `timeout 5000000` and fails with "busy request queued on the peer lock"
  on expiry.
- The public-listener refusal case asserts `acceleratorDaemonConnected hub == False` after the attempt and
  matches a rejected handshake carrying status 404, not any exception.
- The fake daemons run under `forkFinally` into an `MVar` that the main thread asserts holds `Right ()`, so a
  protocol defect fails with its own message rather than as `503 /= 200`.
- The threaded-RTS contract is asserted at runtime with `rtsSupportsBoundThreads` (and `getNumCapabilities`)
  beside the cabal-stanza text check.

#### Validation

The cases above exist and pass in `cabal test hostbootstrap-demo-test` from `demo/`, then the demo host-static
gate.

Dated evidence, 2026-12-04: `WebServerSpec` now counts `DaemonConnected` and `DaemonDisconnected` through the transport's own
`onDaemonEvent` (no production export was needed) across an idle window shorter than a 500 ms reconnect delay and asserts one
connect and no disconnect; the bind-failure case asserts `isAlreadyInUseError` and that a connect to the released public port
fails afterwards; the busy dispatch runs under a 5 s `timeout` that fails with "busy request queued on the peer lock"; the
public-listener refusal asserts a 404 handshake rejection (the client reports it as `MalformedResponse` carrying the 404
head) and that no daemon registered; both fake daemons run under `forkFinally` into an `MVar` the case asserts holds `Right ()`;
and a runtime case asserts `rtsSupportsBoundThreads` and `getNumCapabilities`. The demo suite passed (186 of 186). The demo
The full host static gate then passed on 2026-12-04 (core 5,877 tests, demo 190 tests, `check_code` clean, Python coverage 100%).

#### Remaining Work

None.

### Sprint 24.57: Demo command tests bound their subject [Done]

**Status**: Done
**Implementation**: `demo/test/CommandsSpec.hs`, `demo/src/HostBootstrapDemo/Commands.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: pure extractions only; at most 150 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

#### Objective

`CommandsSpec` ordering, route, and readiness claims hold for the function they name, not for text elsewhere in
`Commands.hs`, and each case name states what the case exercises.

#### Deliverables

- A test helper slices exactly one top-level declaration, ending at the next top-level signature, and matches
  whole identifiers.
- `the cluster action adopts exact provider, reconcile, cordon, readiness, and package order` slices only
  `deployKindAction`; its route choice is a pure function of the context, asserted for a Direct and a VM context.
- The stage-order cases near CommandsSpec 242 and 343 are bounded to their subject declarations.
- The per-provider share readiness command (shareReadinessCommand) and the Harness permission-restore argv are
  pure functions asserted per provider, replacing the whole-file fragment checks near CommandsSpec 545-573.
- The durable-readback source guard near CommandsSpec 895 is replaced by assertions on the per-phase probe that
  Sprint 24.52 makes a pure function of `AssertionPhase`.
- `validated direct context keeps nvkind even if the inner host detects CPU` is renamed to `validated direct
  context selects nvkind; ordinary container selects kind`, since `containerPlan` takes no detection input.
- Source-text guards remain only for "this legacy identifier is absent" and are scoped to declarations.
#### Validation

On 2026-12-04 `cabal test all -w ghc-9.12.4` from `demo/` passed 205 of 205 and the documentation check passed. `CommandsSpec` slices
exactly one declaration with `declarationSlice` (ending at the next top-level signature) for every ordering, route and readiness case, the
direct-context case is renamed to `validated direct context selects nvkind; ordinary container selects kind`, and the share-readiness
command (shareReadinessCommand), the Harness permission restore (`guestShareRestoreCommand`) and the durable readback
(`durableReadbackProbes`, asserted per `AssertionPhase`) are pure functions asserted by value. The cases that spanned two declarations were
retargeted to read both. The remaining whole-file source guards assert only that a retired identifier is absent, which a whole-file scan
holds more strongly than a declaration-scoped one, so they are left whole-file. With `registerRunningProviderDependencyPackage` renamed
out of `runExactVmProvider`, the VM provider-order case fails, the mutation recorded for finding F1569. The other two recorded mutations were not
re-run.

#### Remaining Work

None.


### Sprint 24.58: Demo command refusal tests assert the named refusal [Done]

**Status**: Done
**Implementation**: `demo/test/CommandsSpec.hs`, `demo/src/HostBootstrapDemo/Commands.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: pure extractions and one typed teardown refusal; at most 150 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Every `CommandsSpec` refusal case asserts the specific refusal its name claims, so an earlier unrelated refusal
cannot satisfy it.

#### Deliverables

- The forward-child and parent-join refusals near CommandsSpec 728-766 assert the specific `Left` message (or its
  prefix) of `demoForwardChildPlan` and `demoDirectParentJoin`, and a new case passes `directLift` (or a perturbed
  container lift) for `vm-orchestrator-1 -> vm-project-container-2` and expects the "lift differs" refusal.
- The forbidden host-port field list near CommandsSpec 787 lists each field once; the duplicate `"hostPort ::"`
  becomes `"hostPorts ::"` or is removed.
- `validateAcceleratorReplicaCount 0` is refused, and both refusals' messages contain `haReplicas=`.
- The pid-prefix case catches `IOException`, asserts `"invalid pid file"` in its text, and removes its temp file
  in `finally`.
- The image-build grant case asserts the spec-digest field of a `BuildBinding` built by a pure exported
  constructor against an independent fixture digest, rather than recomputing `demoImageBuildSpecDigest`.
- `verifyHarnessHostArtifacts` raises a typed refusal (or the helper captures stderr), and
  `assertHostTeardownRefused` takes the expected reason, distinguishing "Lifecycle operation remains active",
  "ownership remains", "PID remains", and "cannot inspect".
- The demo's harness safety check reaches core's `testSafetyPreconditions` through its own production probe:
  `demoTestSafety` delegates to an exported `demoTestSafetyWith :: HostConfig -> FilePath -> IO (Either String ())`.
  A `CommandsSpec` case uses a fixture `HostConfig` whose Docker tool is a fake that lists the managed
  control-plane container. There `productionClusterRunning` answers True, and the case asserts
  `Left "a production cluster is already running; refusing to touch production state"`. With no such
  container, the case asserts `Right ()`.

#### Validation

The rewritten cases exist and pass in `cabal test hostbootstrap-demo-test` from `demo/`, then the demo
host-static gate.

Progress on 2026-12-04: the forbidden host-port list names hostPorts ::
instead of repeating `hostPort ::`; `validateAcceleratorReplicaCount` is asserted to refuse 0 and 2 with `haReplicas=` in each
message; and the pid-prefix case catches `IOException`, asserts `invalid pid file` in its text and removes its file in
`finally`. The parent-join refusals assert their exact messages, and the forward-child refusals assert the named
`demo forward child:` reason, and a perturbed lift for `vm-orchestrator-1 -> vm-project-container-2` is refused with the
"VM-to-container lift differs" reason. `checkHarnessHostArtifacts` now raises a typed `HostTeardownRefusal` (with `verifyHarnessHostArtifacts` still exiting through
`die` with its text), the daemon-store open no longer exits through `withHostAcceleratorDaemonStore`, and
`assertHostTeardownRefused` takes the expected reason: a retained PID, a held ownership record, a failed store open and, from a
second thread, a held lifecycle entry each refuse for their own reason. The same-thread hold turns out to refuse with "not
re-entrant", not "lifecycle operation remains active".

Completed 2026-12-04: `demoImageBuildBinding` is the one pure constructor both build routes use, and a `CommandsSpec` case pins the
specification digest it carries to the golden `b15dfb85d20e43c7`, independent of how the digest is derived; `demoTestSafety`
delegates to the exported `demoTestSafetyWith`, and a case with a fake Docker that lists the managed control-plane asserts
`Left "a production cluster is already running; refusing to touch production state"`, then `Right ()` for an unrelated listing.
The typed reasons exposed a latent defect: run concurrently the host-teardown cases failed about one full run in eight on a lock another case held (0 of 40 runs with one thread), where the old any-`ExitFailure` assertion hid it, so `demo/test/Spec.hs` now runs the suite with one test thread (0 of 40 runs fail). The demo suite passed (193 of 193). Core's own `True` and `False` cases for `testSafetyPreconditions` stay owed to Phase 19.

#### Remaining Work

None.

### Sprint 24.59: Runtime-dependency packages are minted for the plan they bind [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Lifecycle.Dependency.Internal`,
`HostBootstrap.Lifecycle.Execution.Internal`, `HostBootstrap.Substrate.Provider.Backend`,
`HostBootstrap.Cluster.Backend` (4; above the § G cap of 3). This is a recorded § G exception: the
signature change threads one witness through the two fixed producer call sites, each a one-argument change,
and no module gains a second contract.
**Sprint budget**: one new named contract, `PlanBinding`, and no call-site adoption beyond the three producer
calls; at most 200 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

`RuntimeDependencyPackage scope planId` declares nominal roles for `scope` and `planId`, but every producer is
polymorphic in both. The plan and scope that bind a package are plain `Text` fields that nothing ties to the
indices. This sprint makes the indices a guarantee: a package is minted only from a witness of the plan it
binds.

#### Deliverables

- `Lifecycle.Dependency.Internal` defines `PlanBinding scope planId`, carrying the plan digest and scope
  commitment text, with nominal roles. Its constructor is used only by `Lifecycle.Execution.Internal`, which
  mints it from a `StepExecution scope planId`.
- `mkProviderRuntimeDependencyPackage`, `mkProviderShareRuntimeDependencyPackage`, and
  `mkClusterRuntimeDependencyPackage` take a `PlanBinding scope planId` in place of the plan and scope `Text`
  arguments, and return a package at those indices.
- The producers in `Substrate.Provider.Backend` and `Cluster.Backend` pass the binding minted from their own
  execution. `Cluster.Backend`'s runtime comparison of the producer gate with the execution's plan digest
  remains: it checks the gate, not the package.

#### Validation

Under `cabal test all` from `core/`:

- a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/RegisterForeignPlanPackage.hs`, registered in `CompileFailSpec`, that
  mints a package from one plan's execution and registers it in another plan's `StepRuntime`, rejected with a
  `Couldn't match type` phrase naming `planId`;
- a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/ForgePlanBinding.hs` that constructs `PlanBinding` outside
  `Lifecycle.Execution.Internal`;
- a `LifecycleDependencySpec` case asserting that a minted package's plan and scope fields equal the
  execution's.

Then the core host-static gate.

Completed 2026-12-08: `PlanBinding scope planId` (constructor `MintedPlanBinding`, nominal roles, readers
`planBindingPlanDigest` and `planBindingScopeCommitment`) is defined in the Cabal-hidden
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`, and
`mintPlanBinding` in `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`
is its only producer, taking a `StepExecution` and the scope commitment text. The three package producers take
the binding in place of the plan and scope `Text`s; the provider backend (registration of a running provider and
of a provider share) and the cluster backend (both registration sites) pass `mintPlanBinding execution scopeCommitment`.
The cluster backend's comparison of the producer gate with the execution's plan digest stays. The wire decoders
build their packages through the private `makePackage`, which Sprint 24.60 puts behind the carried type. The fixtures
`core/hostbootstrap-core/test/compile-fail/RegisterForeignPlanPackage.hs` (a package minted from a binding for
`foreignPlanId` registered in a `StepRuntime scope planId`, rejected with
`Couldn't match type 'foreignPlanId' with 'planId'`, run in the handoff test context where the hidden execution and
dependency modules are visible) and `core/hostbootstrap-core/test/compile-fail/ForgePlanBinding.hs` (the constructor
imported from the hidden module, rejected like `ImportLifecycleDependencyInternal.hs`) are registered in
`CompileFailSpec`. The field case is in `ReconcileSpec` ("a minted runtime-dependency package names the plan digest
and scope of the execution that minted it"), because that suite already builds a real `StepExecution`;
`ProviderBackendSpec`'s retried-registration case also asserts the registered package's plan and scope. The source
guard is the `LifecycleDependencySpec` case "only the execution kernel names the plan binding constructor", which
requires `MintedPlanBinding` in exactly the two modules above across every library source and `demo/src`. The
test fixtures that mint packages (`LifecycleDependencySpec`, `HandoffSpec`, `RecursiveLifecycleSpec`) construct the
binding directly, as the test components see the hidden module.

Ran from `core/` with the focused groups under `timeout 500` (the full core test binary was not started): the
runtime dependency package group (19), `ForgePlanBinding.hs`, `RegisterForeignPlanPackage.hs` and the fixture
inventory, `ReconcileSpec`, `ProviderBackendSpec` and `AuthoritySpec` (852 passed), `HandoffSpec` (262),
`ChainSpec` (69), `ClusterReconcileSpec` with `RecursiveLifecycleSpec` (80), `ClusterWorkloadSpec` (23) and
`ClusterBackendSpec` (114); the demo suite from `demo/` passed 294 of 294. The recorded four-module exception and the
200-line budget held (about 60 production lines).

#### Remaining Work

None.

### Sprint 24.60: Carried runtime-dependency packages are rebound before use [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/test/LifecycleDependencySpec.hs`, `core/hostbootstrap-core/test/HandoffSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Dependency.Internal`, `HostBootstrap.Handoff`,
`HostBootstrap.Handoff.Process` (3 planned; 6 touched, a recorded exception in `#### Validation`)
**Sprint budget**: one new named contract, `CarriedRuntimeDependencyPackage`, and no call-site adoption; at most
300 production Haskell lines. Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/binary_context_config.md`

#### Objective

A package decoded from wire bytes carries no plan witness, yet `runtimeDependencyPackageFromWire` and
`runtimeDependencyPackagesFromBundleWire` return it at caller-chosen indices. `Handoff` instantiates them at
`RuntimeDependencyPackage () ()`. This sprint makes a decoded package unindexed until the receiving frame
rebinds it against its own plan.

#### Deliverables

- The two wire decoders return `CarriedRuntimeDependencyPackage`, which has no `scope` or `planId` index and no
  opener of its own.
- `rebindCarriedRuntimeDependencyPackage :: PlanBinding scope planId -> CarriedRuntimeDependencyPackage ->
  Either Text (RuntimeDependencyPackage scope planId)` is the only way to an indexed package. It refuses when the
  package's plan or scope text differs from the binding.
- `Handoff`'s field decoders and `Handoff.Receiver`'s carrier seeding (`seedProviderDependencyCarrierKernel`)
  hold carried packages and rebind them with the child frame's `PlanBinding` before registration.

#### Validation

Under `cabal test all` from `core/`: `LifecycleDependencySpec` cases rebinding a decoded package under its own
binding (`Right`) and under a binding for another plan digest or scope (each `Left` with its field named).
`HandoffSpec` keeps its round trips over the carried type. A compile-fail fixture
`core/hostbootstrap-core/test/compile-fail/OpenCarriedPackage.hs` passes a `CarriedRuntimeDependencyPackage` to
`withProviderRuntimeDependencyCoordinates` and is rejected. Then the core host-static gate.

Completed 2026-12-08: `CarriedRuntimeDependencyPackage` (a newtype over the unindexed commitment, with no opener) and
`rebindCarriedRuntimeDependencyPackage` are in
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`, and
`runtimeDependencyPackageFromWire` and `runtimeDependencyPackagesFromBundleWire` return the carried type. The
carried view exposes only the coordinates a receiver authenticates (domain, plan, scope, frame, resource, wire and
bundle wire) and the five probe renderers the wire protocol needs. A package naming another plan digest or scope than
the binding is refused with `runtime dependency plan mismatch` or `runtime dependency scope mismatch`.
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs` decodes every field through the
carried type, and `withAuthenticatedProviderDependencyProbeRequest` and `withProviderDependencyReprobeKernel` now take
a `PlanBinding` in place of the plan and scope `Text`s, rebinding before they open any coordinate.
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs` re-encodes the bundle from carried packages.

The earlier lineage admission (Sprint 24.18: the signed binding carries the parent lineage and
`requireProviderDependencyPackageAdmissionKernel` checks the package's exact frame and plan pair against it) is kept
as the admission step and is not re-implemented. A carried package names its producer's plan, not the receiving
frame's, so rebinding it under the child frame's own plan digest would refuse every genuine package. The receiver
instead builds the binding from the lineage's entry for the package's frame and the edge's authenticated scope
(`mintCarriedPlanBinding`, the second and last mint of a `PlanBinding`, in the execution kernel), and
`seedProviderDependencyCarrierKernel` in `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`
takes that lineage and scope and registers only the rebound package; `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`
supplies them. This departs from the deliverable's wording ("the child frame's `PlanBinding`") for the reason above.
The module count is over the cap of 3: the sprint touches the dependency leaf, the execution kernel (the second mint),
`HostBootstrap.Handoff`, `HostBootstrap.Handoff.Process`, `HostBootstrap.Handoff.Receiver` and `HostBootstrap.Command.Child`
(6; about 150 production lines), a recorded exception because the seeding signature and its one caller had to change
together.

New cases: `LifecycleDependencySpec` "a decoded package is rebound only under the binding of its own plan and scope"
(`Right` under the own binding, `Left` with the plan field named and with the scope field named), `HandoffSpec`
"seeding refuses a cluster package and carries a provider package without settlement" (extended: a lineage plan, a
scope and a frame that differ are each refused before registration), and the fixture
`core/hostbootstrap-core/test/compile-fail/OpenCarriedPackage.hs` in the handoff test context. The `HandoffSpec` round
trips run over the carried type unchanged in substance. Three source pins named by failing cases moved with the rename
(`ChainSpec` "authenticated child admission seeds only the shared canonical provider dependency registries",
`LifecycleDependencySpec`'s provider-wire slice and its constructor count).

Ran from `core/` with focused groups under `timeout 500`: the runtime dependency package group with the fixture
inventory and the three new fixtures (73), `HandoffSpec` with `ChainSpec` and `AuthoritySpec` (748),
`ClusterReconcileSpec` with `RecursiveLifecycleSpec` and `ProviderReconcileSpec` (109); the demo suite from `demo/`
passed 294 of 294.

#### Remaining Work

None.

### Sprint 24.61: Chart workload and service activation declarations carry role types [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `core/hostbootstrap-core/test/StepSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`, `HostBootstrapDemo.Commands`
(3; cap 3)
**Sprint budget**: one new named contract, the `ChartWorkloadDeclaration` record with its role newtypes, and
one demo call-site adoption; at most 300 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/architecture/unrepresentable_state.md`

#### Objective

`declaresChartWorkloadResource` takes nine positional `Text` coordinates and stores an anonymous 10-tuple.
`declaresServiceActivation` takes the activation frame and service role as two bare `Text`s. Admission checks
only that each field is non-empty, so a swapped release and namespace, or a swapped activation frame and
service role, validates and is sealed into the canonical plan. § HH makes each role a type.

#### Deliverables

- `HostBootstrap.Step` defines one newtype per role: `ChartArtifactDigest`, `ChartRelease`, `ChartNamespace`,
  `ChartValuesDigest`, `ImageIdentity`, `WorkloadKey`, `WorkloadDigest`, `ActivationFrame`, and `ServiceRole`.
  It reuses any newtype the tree already defines for the same role.
- `ChartWorkloadDeclaration` is a named record of those types plus the effect list. Its constructor is private
  and its smart producer refuses an empty field. `declaresChartWorkloadResource` takes the record, and
  `stepChartWorkloadResourceDeclarations` returns records, not tuples.
- `declaresServiceActivation` takes `ActivationFrame` and `ServiceRole`.
- `Lifecycle.Plan` validates and encodes the record. The canonical plan bytes are unchanged, so no plan format
  version moves. The demo's `declaredChartStep` builds the record.

#### Validation

Under `cabal test all` from `core/` and `cabal test hostbootstrap-demo-test` from `demo/`:

- a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/SwapChartDeclarationRoles.hs`, registered in `CompileFailSpec`,
  that passes a `ChartNamespace` where `ChartRelease` is expected and is rejected with `Couldn't match type`;
- a `ProjectPlanSpec` golden case that the canonical plan bytes of the existing chart fixture are unchanged;
- `StepSpec` refusal cases for an empty field through the smart producer.

Then the core and demo host-static gates.

Completed 2026-12-08: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs` defines the nine
role newtypes (`ChartArtifactDigest`, `ChartRelease`, `ChartNamespace`, `ChartValuesDigest`, `ImageIdentity`,
`WorkloadKey`, `WorkloadDigest`, `ActivationFrame`, `ServiceRole`; the tree defined no newtype for these roles, so none
was reused), the `ChartWorkloadDeclaration` record with a private constructor, ten readers, and
`mkChartWorkloadDeclaration`, which refuses an empty coordinate by naming it. `declaresChartWorkloadResource` takes the
record, `stepChartWorkloadResourceDeclarations` returns records, and `declaresServiceActivation` takes `ActivationFrame`
and `ServiceRole` (`stepServiceActivationDeclarations` returns them). `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`
validates and encodes the record and unwraps it to the unchanged `ChartWorkloadResource` and execution-node tuple, so
the canonical bytes and the plan format version do not move. `demo/src/HostBootstrapDemo/Commands.hs` builds the record
in `declaredChartStep`; a coordinate the producer refuses leaves the chart step without a chart declaration, which plan
admission then refuses (the demo's coordinates are non-empty by construction). `chartWorkloadFixture` in
`core/hostbootstrap-core/test/Fixture.hs` carries the test call sites.

New cases: the fixture `core/hostbootstrap-core/test/compile-fail/SwapChartDeclarationRoles.hs`, registered in
`CompileFailSpec` and rejected with `Couldn't match expected type` naming `ChartRelease` and `ChartNamespace`;
`ProjectPlanSpec` "the chart workload declaration's canonical bytes are the golden framing of its role fields"; and the
`StepSpec` group "chart workload declarations" (a full declaration reads each role back, each of the nine empty
coordinates is refused by name, a declaration is carried by exactly the step it was declared on). The `SealedExportInventory`
pin for `HostBootstrap.Step` moved with the new exports. Core files edited: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs` and `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs` (both
demanded by the deliverables).

Ran from `core/` with focused groups under `timeout 500`: `StepSpec`, `ProjectPlanSpec` and `BudgetSpec` (127),
`AuthoritySpec` with the fixture inventory and the public compile-fail group (418), the indexed project-plan group with
`CLISpec` and `TeardownSpec` (413), `ReconcileSpec` with `RecursiveLifecycleSpec` (207); the demo suite from `demo/`
passed 294 of 294.

#### Remaining Work

None.

### Sprint 24.62: The prepared chart workload carries role types to the wire [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Cluster.Workload`, `HostBootstrap.Cluster.Backend`,
`HostBootstrap.Lifecycle.Dependency.Internal` (3; cap 3)
**Sprint budget**: no new named contract; at most 300 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Sealed `PreparedChartWorkload` retains artifact, release, namespace, values digest, image, workload key, role,
cluster key, and call digest as bare `Text`. Its mint and its eliminator `withPreparedChartWorkloadParts` pass
them positionally, and so do the `Cluster.Backend` consumer and `runtimeDependencyChartRequest`. A swap at any
of these stages compiles. The call digest also agrees with the swap, so no check catches it.

#### Deliverables

- `PreparedChartWorkload` holds the Sprint 24.61 role types for those coordinates, plus `ClusterKey` and
  `ChartCallDigest` newtypes.
- `withPreparedChartWorkloadParts` yields a record of those types rather than a positional lambda.
- `runtimeDependencyChartRequest` and the `Cluster.Backend` Helm transaction take the record. They unwrap a
  role only where it becomes a `helm` argument.

#### Validation

Under `cabal test all` from `core/`: a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/SwapPreparedChartRoles.hs` that
passes the namespace field where the release is expected in the chart request is rejected, and the existing
`ClusterWorkloadSpec` install and cleanup cases pass unchanged. Then the core host-static gate.

Completed 2026-12-08: the nine role newtypes of Sprint 24.61 now live in
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`, the lowest
module that needs them, because the chart request is encoded there and that leaf cannot import `HostBootstrap.Step`;
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs` imports and re-exports them, so its
public names and the plan bytes are unchanged. The same leaf adds `ChartCallDigest` and the `ChartRequest` record
(role-typed call digest, artifact, release, namespace and image, plus the deployment, activation revision and values
`Text`s). `runtimeDependencyChartRequest` and `withRuntimeDependencyChartRequest` take and yield the record, and
`renderRuntimeDependencyChartResponse` and `verifyRuntimeDependencyChartResponse` take a `ChartCallDigest`.
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs` retypes `PreparedChartWorkload`, adds `ClusterKey`, and
replaces the positional lambda of `withPreparedChartWorkloadParts` with one `PreparedChartParts` record (readers only;
its constructor stays in the module). `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs` builds the request
record from the parts, and its Helm transaction (`serveClusterChartRequest`) takes the decoded record and unwraps the
roles once, where they become `helm` and `kubectl` arguments. The deployment, activation revision and values stay
`Text`: they are readiness and document fields rather than roles the sprint names. The module count is 4 (the
re-export in `Step.hs` is the fourth), a recorded overrun of the cap of 3.

New case: the fixture `core/hostbootstrap-core/test/compile-fail/SwapPreparedChartRoles.hs`, registered in
`CompileFailSpec` in the handoff test context, which passes the namespace where the release is expected in the chart
request and is rejected with `Couldn't match expected type`. The `LifecycleDependencySpec` chart request cases moved to
the record. The fixture `core/hostbootstrap-core/test/compile-fail/SwapChartDeclarationRoles.hs` diagnostic moved to
the type's defining module name.

Ran from `core/` with focused groups under `timeout 500`: `ClusterWorkloadSpec` (23, install and cleanup cases
unchanged), `ClusterBackendSpec` (114), `LifecycleDependencySpec` with `AuthoritySpec` and the new fixture (418), the
whole compile-fail and fixture inventory group (1019, the one stale diagnostic fixed and re-run green), `ChainSpec` with
`HandoffSpec` and `SchemaSpec` (391), `ReconcileSpec` with `TeardownSpec`, `ProjectPlanSpec` and `StepSpec` (336); the
demo suite from `demo/` passed 294 of 294.

#### Remaining Work

None.

### Sprint 24.63: The execution package and carried resource carry role types [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`, `core/hostbootstrap-core/test/compile-fail/`
**Production modules**: `HostBootstrap.Lifecycle.Execution.Internal`, `HostBootstrap.Lifecycle.Execution.Core`,
`HostBootstrap.Reconcile`, `HostBootstrap.Lifecycle.Plan`, `HostBootstrap.Lifecycle.Dependency.Internal`,
`HostBootstrap.Step`, `HostBootstrap.Cluster.Workload`, `HostBootstrap.Handoff.Receiver`, `HostBootstrap.Chain`,
`HostBootstrap.Command.Child` (10; cap 3, a recorded overrun: the carried resource lives in the lowest representation
unit, the chart declaration had to move below the execution package it is now a field of, and each carried-resource
reader has a consumer)
**Sprint budget**: no new named contract; at most 300 production Haskell lines. If `HostBootstrap.Chain`'s
`mintSettledCarriedResource` call site needs more than an argument wrap, split it into its own sprint.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

`PlanExecutionPackage` and `mintPlanExecutionPackage` take five positional `Text`s: spec digest, plan digest,
config digest, node identity, and profile. `CarriedResource` and `mintSettledCarriedResource` take key,
generation, and version as `Text Word64 Word64`, and frame and operation as two adjacent `Text`s.
`executionNodeChartWorkload` is an 11-tuple. Transposing any pair compiles and binds execution authority or
carried ownership to the wrong coordinate.

#### Deliverables

- Role newtypes for the spec, plan, and config digests, the resource generation, the observation version, the
  frame, and the operation key replace those positional arguments and fields. Any role type the tree already
  defines is reused.
- `executionNodeChartWorkload` holds the Sprint 24.61 `ChartWorkloadDeclaration` record plus the cluster key,
  not an 11-tuple.

#### Validation

Under `cabal test all` from `core/`: a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/SwapCarriedGenerationVersion.hs`
that passes an observation version where the generation is expected to `mintSettledCarriedResource` is rejected.
The existing `ReconcileSpec` carrier and package cases pass. Then the core host-static gate.

Completed 2026-12-08: `core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs`
defines `ResourceGeneration`, `ObservationVersion`, `CarriedFrame`, and `CarriedOperation`, and `CarriedResource`,
`mintTransferredCarriedResource`, `mintSettledCarriedResource` and their readers take and yield them (the resource key
stays `Text`, as the sprint names no key role). `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`
defines `ExecutionSpecDigest`, `ExecutionPlanDigest`, and `ExecutionConfigDigest` and `PlanExecutionPackage` and
`mintPlanExecutionPackage` hold them; the public step-execution digest accessors still return `Text`, unwrapped there.
`executionNodeChartWorkload` is `Maybe (ChartWorkloadDeclaration, ClusterKey)`. To make that field expressible,
`ChartWorkloadDeclaration`, its constructor function, its readers, and `ClusterKey` moved down to
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs`, and
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs` and
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs` re-export them, so no public name changed. The plan kernel
`projectPlanExecutionTermsKernel` returns the role types and the declaration, and
`withExecutionChartWorkloadResourceKernel` rebuilds the resource's retained coordinates through one helper shared with
`withProjectChartWorkloadResourceKernel`. `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs` wraps a generation,
version, frame, and operation where it mints a settled carried resource and unwraps them only where it rebuilds a
`ResourceHandle` and an `OwnershipReceipt`; `core/hostbootstrap-core/src/HostBootstrap/Chain.hs` and
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs` unwrap the settlement frame where it becomes a stable-record
coordinate, and `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs` wraps the
transferred generation, the descriptive version 1, and the operation.

New case: the fixture `core/hostbootstrap-core/test/compile-fail/SwapCarriedGenerationVersion.hs`, registered in the
representation unit group of `CompileFailSpec`, which passes an observation version where the generation is expected to
`mintSettledCarriedResource` and is rejected with `Couldn't match expected type 'ResourceGeneration' with actual type
'ObservationVersion'`. The `ReconcileSpec` carrier cases, the `ProjectPlanSpec` execution-terms case, and one `HandoffSpec`
source-shape pin moved onto the role types.

Ran from `core/` with focused groups, each under `timeout`: `ReconcileSpec` with `ProjectPlanSpec` and `StepSpec` (224),
`HandoffSpec` (262), `ChainSpec` and `AuthoritySpec` (green in the combined 748-test run, whose one failure was the
`HandoffSpec` pin, fixed and re-run), the compile-fail and fixture inventory group (1,020, one failure being the new
fixture's registration, moved to the representation group and re-run green), `ClusterWorkloadSpec` (23),
`LifecycleDependencySpec` with `BudgetSpec` and `SchemaSpec` (124), `CLISpec` with `TeardownSpec`,
`ClusterReconcileSpec`, and `DocValidatorSpec` (329), `ClusterBackendSpec` with `RecursiveLifecycleSpec` (160); the demo
suite from `demo/` passed 294 of 294. `fourmolu` and `hlint` are clean on the production files; the remaining hlint
suggestions in the spec files are not from this sprint.

#### Remaining Work

None.

### Sprint 24.64: The chart preparer requires the workload and partition binding [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload/Binding.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`, `demo/src/HostBootstrapDemo/Commands.hs`,
`demo/src/HostBootstrapDemo/ClusterConfig.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`core/hostbootstrap-core/test/BudgetSpec.hs`, `core/hostbootstrap-core/test/ClusterWorkloadSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/PrepareChartWithoutBinding.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Workload.Binding`, `HostBootstrap.Cluster.Workload`,
`HostBootstrap.Cluster.Budget`, `HostBootstrap.Lifecycle.Execution.Internal`, `HostBootstrap.Config.Class`,
`HostBootstrap.Reconcile`, `HostBootstrapDemo.Commands`, `HostBootstrapDemo.ClusterConfig`,
`HostBootstrapDemo.Config` (9; cap 3; the overrun is the core-wide execution projection that
[the rationale](rationale.md) records, shared with the demo cluster slice sprint, and was not splittable because the
witness needs the budget kernel, the execution, and both demo call sites at once)
**Sprint budget**: one new named contract, the `ChartWorkloadBinding` witness, and one demo call-site adoption;
at most 300 production Haskell lines. The execution projection and the plan-free identity kernels took about 450.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`,
`documents/engineering/resource_budgeting.md`

#### Objective

Sprints 24.24 and 24.25a give the chart declaration a workload key and digest and a caller-free equality with
the generative `PlannedWorkloadSet` and `BudgetPartition`. Only `BudgetSpec` called
`withMatchingChartWorkloadDeclaration`, `withPlannedWorkloadSet`, and `withBudgetPartition`. The production
preparer discarded the declared workload digest, so a chart deployed whether or not its declaration matched any
planned workload. This sprint makes the binding a precondition of preparation.

#### Deliverables

- `withMatchingChartWorkloadDeclaration` yields an opaque `ChartWorkloadBinding scope planId chartId clusterId`
  witness on a match instead of bare `Text` fields.
- `withPreparedActivatedChartWorkload` requires that witness for its chart and cluster resources, so preparation
  cannot run without a matched workload set and partition.
- The demo's chart action derives its `PlannedWorkloadSet` and `BudgetPartition` from its own execution
  (`withExecutionClusterBudget`, the execution projection recorded in [the rationale](rationale.md)) and obtains the
  witness before preparation. `declaredChartStep` declares the key and digest the pure derivation
  (`demoClusterBudgetPlan`) produces, which are bare-hex SHA-256 values, not an fnv64 key and a `sha256:`-prefixed
  digest.

#### Validation

Under `cabal test all` from `core/` and `cabal test hostbootstrap-demo-test` from `demo/`:

- `BudgetSpec` asserts the witness is produced for the exact declaration and refused, with no continuation,
  for a drifted key or digest;
- `ClusterWorkloadSpec` prepares only with the witness;
- a compile-fail fixture `core/hostbootstrap-core/test/compile-fail/PrepareChartWithoutBinding.hs` that calls the
  preparer without the witness is rejected;
- `CommandsSpec` asserts that the demo's declared key and digest equal those derived from its configured
  workloads.

Dated evidence, 2026-12-08: `withMatchingChartWorkloadDeclaration` now yields `ChartWorkloadBinding` (private
constructor, accessors `withChartWorkloadBindingDetails`, `chartWorkloadBindingWorkloadKey`,
`chartWorkloadBindingWorkloadDigest`) and `withPreparedActivatedChartWorkload` takes it first and refuses a binding
whose key differs from the chart's declared one. The execution projection is `cfgResourceEnvelope`, a defaulted
`ProjectCfg` method that `stepExecutionFor` reads from the exact admitted configuration into the execution package;
`withExecutionClusterBudget` derives the validated budget, provider admission, verified workload set, partition, and
the cluster slice from it. The plan-free digest kernels (`workloadSetIdentity`, `budgetPartitionIdentity`,
`chartDeclarationIdentity`, `clusterBudgetPlan`) are the functions the generative values also call, so the declaration
and the derivation cannot disagree. `core/` ran `BudgetSpec` (including "the execution-bound cluster budget is the
plan-free derivation and the plan-bound budget", "an execution-bound workload set that exceeds the budget refuses and
names the exceeded resource", and "the stable chart declaration matches only its exact generative workload partition"),
`ClusterWorkloadSpec` (all 23 cases, now preparing through the witness), the compile-fail case
`PrepareChartWithoutBinding.hs`, and `DocValidatorSpec` (39 passed). `demo/` ran 328 of 328, including the new
"the demo cluster slice is the envelope less the provider overhead and the chart declares that partition". The demo's
declared cluster workload model (a bundled object-store and registry workload and the web service at the configured
HA replicas, over the 1 CPU, 1 GiB, 2 GiB provider overhead) is the project's own and lives in
`demoClusterBudgetShape`. The live `10/10` matrix is owed to the next acceptance run, where a mismatch between the
declared and derived key would surface as the binding refusal.

#### Remaining Work

None.

### Sprint 24.65: The demo's web role serves its marker under the engine-minted durable path [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Web/Server.hs`,
`demo/test/WebServerSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Web.Server` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. The listener and accelerator deliverables
this sprint first named were split into Sprints 24.86, 24.87, and 24.88 ([the rationale](rationale.md)) because they need a
core service-engine change and the accelerator role's redesign.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

The demo's web application created and used its durable root at the literal `/var/lib/hostbootstrap-demo-data/web`, and
checked the directory itself, although the role engine already mints the role's durable root (`HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT`
joined with the service identity, which the pod sets to the same in-node path). This sprint makes the marker route read and
write a path the engine's durable root minted, so the web module owns no durable location. Sprint 24.51's `PublicPort` and
`AcceleratorPort` role types came first.

#### Deliverables

- The web role's handler mints the marker path with `serviceDurablePath` under `withServiceDurableRoot` and first makes the
  root exist through a core-executed `writeDurable`, so `serveWebWithConfig` takes the marker file as an argument and neither
  creates nor checks a directory.
- `HostBootstrapDemo.Web.Server` names no durable literal; its marker route reads and writes only the one file it is given.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: `WebServerSpec` cases that the marker route writes only the granted file
and creates no directory (an absent parent surfaces as the failure it is), and that the web server source names no durable
literal and no directory creation; and a `CommandsSpec` guard that the web role mints its marker and ready paths through the
engine's durable root.

Dated evidence, 2026-12-08: `serveWebWithConfig` now takes the marker path, `appAtMarkerPath` is the application over it
(`appAtDurableRoot` stays as the directory-taking wrapper tests use), the in-node literal and the directory check are gone from
`demo/src/HostBootstrapDemo/Web/Server.hs`, and `demoServices` mints `<root>/marker` and `<root>/ready` through `serviceDurablePath`.
The on-disk location is unchanged, because the engine's root for the `web` service is the pod's `HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT`
(the in-node durable path) joined with `web`, which is the literal's value; the live `durable-readback` case is the observation
that confirms it and is owed to Sprint 24.83. New `WebServerSpec` cases "the marker route reads and writes only the one marker
file it is given" and "the web server owns no durable location and creates no directory", and the `CommandsSpec` case "the web
role's marker path is a durable path the engine's durable root minted". The demo suite passed 338 of 338. The test-side
durable-root mint the earlier note asked for is not needed and is not added: the web application takes a plain marker path, so a
test supplies a temporary file and no core test mint exists to forge a `DurablePath`.

#### Remaining Work

None.

### Sprint 24.66: The demo workspace carries the core build memory bound [Done]

**Status**: Done
**Implementation**: `demo/cabal.project`, `demo/test/CommandsSpec.hs`
**Production modules**: none
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cabal_layout.md`

#### Objective

`core/cabal.project` pins `jobs: 1` and `package * ghc-options: +RTS -M6144M -xr18432M -RTS`, on the stated
ground that the build configuration is the only place that bound can live. `demo/cabal.project` also compiles
`hostbootstrap-core` from local source, and it is a leg of the host static gate, but it carries neither
setting. A demo build therefore runs with Cabal's default parallel jobs and unbounded GHC heaps.

#### Deliverables

- `demo/cabal.project` carries the same `jobs: 1` and `package *` `ghc-options` RTS bound as
  `core/cabal.project`, with a comment pointing at the core rationale.

#### Validation

A demo test reads both `cabal.project` files and asserts that their `jobs:` line and their `package *`
`ghc-options` line are equal. It passes under `cabal test hostbootstrap-demo-test` from `demo/`, followed by
the demo host-static gate.

Dated evidence, 2026-12-04: `demo/cabal.project` carries `jobs: 1` and the `package *` RTS bound with a comment pointing at the core rationale,
and the `CommandsSpec` case "the demo and core workspaces carry the same build memory bound" asserts the two files' `jobs:` and
RTS `ghc-options` lines are equal; it passed. The full host static gate then passed on 2026-12-04 (core 5,877 tests, demo 190 tests, `check_code` clean, Python coverage 100%).

#### Remaining Work

None.

### Sprint 24.67: The demo cluster slice comes from the plan-indexed budget partition [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/ClusterConfig.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Workload.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`, `core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs`,
`demo/test/CommandsSpec.hs`, `core/hostbootstrap-core/test/BudgetSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.ClusterConfig`, `HostBootstrapDemo.Config`,
`HostBootstrap.Cluster.Budget`, `HostBootstrap.Cluster.Workload`, `HostBootstrap.Lifecycle.Execution.Internal`,
`HostBootstrap.Config.Class`, `HostBootstrap.Reconcile`, `HostBootstrap.CLI.Bare` (9; cap 3; the same core-wide
execution projection as the chart binding sprint, recorded in [the rationale](rationale.md), plus the typed provider
overhead the Bare route needs, recorded in [the rationale](rationale.md#a-provider-with-no-guest-declares-no-overhead-explicitly-and-only-a-backend-without-a-guest-may))
**Sprint budget**: no new named contract and one demo call-site adoption; at most 300 production Haskell lines.
Split before implementation if either cap would be exceeded.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/resource_budgeting.md`, `documents/engineering/cluster_lifecycle.md`,
`documents/engineering/schema.md`

#### Objective

Development-plan standards § O fixes the budget chain: a plan-indexed `ValidatedBudget`, the provider's
`EffectiveBudget`, a `PlannedWorkloadSet` whose fit is verified, and a `BudgetPartition` that mints exact
frame-local slices before any wall or reconcile effect. The core suites exercise every kernel, but the demo's
cluster step (`deployKindAction`) mints its `ResourceSlice` with withActionResourceSlice from the planned
cluster and its config's cluster resources, so no production path runs the chain. This sprint puts the demo's
cluster slice behind it. Sprint 24.64's chart binding derives the same workload set and partition first.

#### Deliverables

- The demo's cluster step mints `ValidatedBudget` with `withValidatedBudget` from the exact plan its execution
  package was produced from and the config's resource envelope, admits the provider budget with
  `admitProviderBudget`, verifies the planned workloads with `verifyPlannedWorkloadFit`, and partitions with
  `withBudgetPartition`, sharing the `PlannedWorkloadSet` and `BudgetPartition` derivation Sprint 24.64 gives
  the chart action.
- `deployKindAction` takes its `ResourceSlice` from `withResourceSliceFor` over that partition. A workload set
  that does not fit, or a partition with no or duplicate slices for the planned cluster, refuses before any
  provider, cordon, or cluster effect.
- withActionResourceSlice has no caller and is deleted from `HostBootstrap.Cluster.Budget`.
- The Bare cluster route takes its slice from the same chain. Its provider is the host Docker daemon with no guest, so
  its `ClusterBudgetShape` declares the typed `providerKeepsNothing` overhead over `DockerNodeBackend`, which the chain
  admits only for a backend without a guest; the route's cluster still takes its whole configured envelope.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/` and `cabal test all` from `core/`:

- a `CommandsSpec` case over the pure budget-admission step for the demo default resources yields a cluster
  slice whose CPU, memory, and storage equal the partition's cluster share;
- a `CommandsSpec` case whose planned workloads exceed the budget returns the `verifyPlannedWorkloadFit`
  `BudgetError` naming the exceeded resource, and the step runs no provider or cluster effect;
- a scoped `CommandsSpec` guard that `deployKindAction` names no withActionResourceSlice, and `BudgetSpec`
  passes with withActionResourceSlice deleted.

Then the core and demo host-static gates, and the live `10/10` matrix, which Sprint 24.83 owns.

Dated evidence, 2026-12-08, the demo half: `deployKindAction` no longer names withActionResourceSlice. It derives
the pure partition first (`demoClusterBudgetPlan`, which refuses a workload set that overflows the envelope with the
`WorkloadOverflow` error naming the exceeded resource, and a slice below the provider minimum, before the provider
dependency, the cordon, or any cluster effect), then runs `withExecutionClusterBudget` over the execution, the
carried planned provider, and the cluster resource, and takes the `ResourceSlice` from `withResourceSliceFor`. The
slice is the configured envelope less the provider overhead the demo declares (1 CPU, 1 GiB, 2 GiB), so the default
6 CPU, 10 GiB, 80 GiB envelope yields a 5 CPU, 9 GiB, 78 GiB cluster slice. The provider backend is the lane's own
(`demoProviderBackend`: the Direct lane keeps its nodes on the host Docker daemon, every other lane is the substrate's
VM provider). `CommandsSpec` gained "the demo cluster slice is the envelope less the provider overhead and the chart
declares that partition", "the demo cluster budget refuses a workload set that exceeds the envelope, naming the
exceeded resource", and "deployKindAction names no action-local resource slice", and the adopter stage-order case
now lists the budget derivation before the provider dependency. `BudgetSpec` gained the execution-bound cases named
under the chart binding sprint plus "an overhead that leaves no effective budget refuses before any slice is minted"
and "a cluster slice below the provider minimum refuses before any slice is minted". The demo suite passed 328 of
328 and `DocValidatorSpec` 39 of 39.

Dated evidence, 2026-12-08, the Bare half and the deletion: the decision is the typed `ProviderOverhead` recorded in
[the rationale](rationale.md#a-provider-with-no-guest-declares-no-overhead-explicitly-and-only-a-backend-without-a-guest-may),
with the rejected alternatives. `ClusterBudgetShape.clusterOverhead` is now a `ProviderOverhead` with private
constructors; `providerKeepsBack` takes a positive `ResourceBudget` and `providerKeepsNothing` declares that the
provider has no guest. The partition kernel is one function over that type (`withBudgetPartition` is it applied to a kept
overhead, so its signature is unchanged), and `withExecutionClusterBudget` refuses `providerKeepsNothing` for any
backend `backendKeepsNoGuestOverhead` does not name (`DockerNodeBackend` and `BareLinuxBackend` only). The partition
identity encodes the absence as the non-numeric field `overhead:none`. `bareClusterAction` in
`core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs` now reads its envelope through `cfgResourceEnvelope`, runs
`withExecutionClusterBudget` over the carried planned provider, `DockerNodeBackend`, and a declared shape (one
control-plane workload of 1 CPU, 1 GiB, and 1 GiB, with that minimum, no overhead), and takes its slice from
`withResourceSliceFor`; it names no withActionResourceSlice. withActionResourceSlice and its export are deleted from
`HostBootstrap.Cluster.Budget`, and the sealed-export inventory pin in
`core/hostbootstrap-core/test/SealedExportInventory.hs` drops it and adds the three new exports. The demo declares its
overhead as `providerKeepsBack`. `BudgetSpec` (73 of 73) gained "a cluster that declares no provider overhead takes the
whole effective budget on a host Docker backend", "a declared zero overhead is refused for every backend that runs a
guest" (Colima, Lima, Incus, WSL2), "a no-overhead cluster still refuses an overflowing workload set and an unusable
slice", "the overhead encodes into the partition identity without collision", and "the Bare route's cluster takes its
whole configured envelope through the execution budget chain" (the default 2 CPU, 2 GiB, 8 GiB envelope yields a
2 CPU, 2 GiB, 8 GiB slice, and a 512 MiB envelope refuses with the workload overflow); "an action-local slice retains the
exact planned resource and closed budget" moved onto the partition as "a partition slice retains the exact planned
resource and its closed budget". The plan-free `clusterBudgetPlan` has no provider and cannot apply the backend check,
which stays in the execution chain, the only place a slice is minted. The live `10/10` matrix and a live Bare
`cluster-live` confirmation are not claimed here; Sprint 24.83 owns them.

#### Remaining Work

None.

### Sprint 24.68: The demo's WSL global wall settles through the provider wall reservation [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one demo provider adoption and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/wsl2.md`, `documents/engineering/resource_budgeting.md`

#### Objective

The demo's WSL2 VM deployment supplies its prepared provider provision to the owning backend.
The shared root lifecycle drives retained WSL reachability, stop and deletion under their
prepared gates for Production and Harness.

#### Deliverables

- The WSL VM-up step uses `runWsl2ProviderProvisionCall` before settling provision and publishing readiness.
- The demo's ordinary effect interpreter refuses direct wall effects. WSL2 cleanup uses the prepared root provider route.
- The portable demo cases guard the provider call and the absence of direct wall mutation.

#### Validation

`CommandsSpec.hs` verifies “the VM deployment performs exact provider settlement before package registration” and
“WSL2 reachability requires the prepared root provider route”. The core wall reservation and retained generation
controls exercise the refusal paths independently. The Windows and WSL2 acceptance phase owns the live wall run.

On 2026-12-20, native x86_64 Ubuntu 24.04.5 built `hostbootstrap-demo-test` with GHC 9.12.4 and
Cabal 3.16.1.0. The first invocation passed a malformed selector and ran no cases. The corrected exact-case
selection passed all four cases in 1.72 seconds, including the two above, provider reverse admission and
adoption of the owned provider interfaces. Fourmolu and HLint passed on the changed production source.
The readability scan found a deeply nested provisioning callback. Naming the prepared node reconciliation
and keeping its rank-polymorphic continuation at the resource boundary cleared the findings. The 28-input
scan exited 0 and the four exact provider and copy-source cases passed again in 1.10 seconds.

#### Remaining Work

None.

### Sprint 24.69: Demo cluster consumers take profile, cluster, and durable paths from the exact plan [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/src/HostBootstrapDemo/ClusterConfig.hs`, `demo/test/CommandsSpec.hs`, `demo/test/ClusterConfigSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config`,
`HostBootstrapDemo.ClusterConfig` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. Split by consumer group
(forward cluster consumers; teardown and mount consumers) if the estimate exceeds the cap.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/engineering/cluster_lifecycle.md`,
`documents/architecture/harness_workflow.md`, `documents/architecture/build_and_run_model.md`

#### Objective

Every cluster name, path, and profile a demo consumer uses is a projection of the exact `ProjectPlan` the
command retained, so no independent argument can disagree with it. Today `containerPlan` takes a
`ClusterProfile` its call sites compute as `clusterProfileOf` of the config, together with the context's
source root; `deployKindAction`, the chart, mount, and teardown consumers reread `RunProfile`/`ClusterProfile`
and the filesystem root the same way; and the guest alias, Kind-node, and pod durable paths
(`/var/tmp/hostbootstrap-demo-data`, `/var/lib/hostbootstrap-demo-data`) are fixed demo constants.

#### Deliverables

- One plan projection returns the cluster profile, cluster plan, canonical host durable root, guest alias
  target, and in-node durable path for the executing scope; `containerPlan` takes that projection, not a
  `ClusterProfile` argument.
- `deployKindAction`, the chart activation root, the Direct cluster plan, the durable-share mount, and the
  teardown consumers read the profile and paths from that projection; no consumer calls `clusterProfileOf`.
- The guest alias path, the Kind `extraMounts` `containerPath`, and the chart's durable `hostPath` values are
  rendered from the projection's in-node path, so changing it changes every rendering together.
- A projection requested for a scope other than the retained plan's refuses before any effect.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: `CommandsSpec` cases that the projection for a
Production plan and for a Harness plan yields the expected profile, cluster name, and durable paths, and that
`containerPlan` of the projection names the same cluster as the plan; a `ClusterConfigSpec` case that the
rendered `containerPath` equals the projection's in-node path; and a scoped guard that no consumer outside the
projection calls `clusterProfileOf`. Then the demo host-static gate and the live `10/10` matrix on the next
acceptance run.

Dated evidence, 2026-12-08, first half (the forward cluster consumers), split from the rest because the full consumer list exceeds
the sprint's three-module and 400-line caps (about 37 `clusterProfileOf` sites remain). `demo/src/HostBootstrapDemo/ClusterConfig.hs` now
holds the projection: `demoScopeProjection` takes the retained plan's configuration digest and the configuration and returns an opaque
`DemoScopeProjection` carrying the cluster profile, the explicit-GPU flag, the source root, the canonical host durable root, the guest alias
target, and the in-node durable path `demoInNodeDurablePath`, and it refuses a configuration that does not re-render to the retained
digest. That digest covers the run profile, so a projection requested for another scope than the retained plan's refuses before any
effect; `demoOwnedScopeProjection` is the separately named variant for readers of a still-owned generated config (the assertion reader).
A `ProjectPlan` is not reachable from a `StepExecution` (see Sprint 24.64), so the retained plan is represented by its config digest
(`stepExecutionConfigDigest`), the same digest `canonicalDemoConfigProjection` already checks. `containerPlan` now takes the projection, and
`deployKindAction`, `requireDeclaredDemoCluster`, `demoClusterKubeconfigPath`, the object-store, registry, push-image, chart, and
accelerator-daemon actions, and the assertion reader take it through `stepScopeProjection`. The Kind `extraMounts` `containerPath`
(`renderExactClusterConfig`, `verifyExactClusterConfig`, `withExactPlanOwnedClusterConfig` take the in-node path), the chart's
`durable.nodePath` value and the `demo/chart/templates/deployment.yaml` `hostPath` and mount lines it feeds, and the accelerator daemon
manifest all render from `scopeInNodePath`. New cases: `CommandsSpec` "the exact plan projection yields the scope's profile, cluster, and
durable paths" (Production and Harness profiles, cluster names, durable roots, and both cross-scope refusals) and "the chart and daemon
manifest render their durable paths from the projection's in-node path", and `ClusterConfigSpec` "the rendered containerPath is the
projection's in-node path, and every rendering follows it". The demo suite passed 299 of 299; `fourmolu` and `hlint` are clean on the
changed files. The live `10/10` matrix is owed to the next acceptance run.

Dated evidence, 2026-12-08, second slice, small: the container-frame consumers whose execution is the cluster's now read the scope from the
projection. `deployChartAction` takes its scope commitment from the new `demoScopeCommitment` of the projection (`deployKindAction` shares
it), `discoverDirectDockerHostDataPath` takes the projection instead of the configuration, and `demoAssertReversed` and the assertion
durable root read the profile and source root from `demoOwnedScopeProjection`. The demo suite passed 328 of 328.

Dated evidence, 2026-12-08, third slice (the remaining consumers): every `clusterProfileOf` site in
`demo/src/HostBootstrapDemo/Commands.hs` (34 at the start of the slice) now reads the projection, and `Commands.hs` names
`clusterProfileOf` nowhere. The decision for the plan-authoring sites (`demoVmBackedStackAt`, `demoLinuxGpuChain`,
`demoLinuxGpuChainAt`, `demoForwardChildPlan`, the provider, share, and alias probe descriptions, and the `demoGuestAliasReverse`
and `demoProviderReverse` callbacks), which run before or apart from a retained plan and so have no retained digest, is one
authoring-time constructor, `demoAuthoredScopeProjection`, in `demo/src/HostBootstrapDemo/ClusterConfig.hs`. It is total because
the configuration it reads is the one the plan will retain, and the execution-time consumers of that plan take the digest-checked
`demoScopeProjection` of the same configuration, which refuses any other; threading a digest to authoring was rejected because none
exists there. A declaration that holds a step execution must not use it, and a `CommandsSpec` guard pins that twelve such
declarations (`runVmUp`, `runCopySource`, `runExactVmShare`, `runExactVmProvider`, `runDirectProviderReservation`,
`runExactDirectProvider`, `withDemoResolvedExposure`, `withHostAcceleratorExposure`, `startHostAcceleratorDaemonAction`,
`prepareDemoServiceActivationFor`, `deployKindAction`, `deployChartAction`) name neither it nor `authoredProfile`. Those
declarations obtain the digest-checked projection through `stepScopeProjection`, take their scope commitment from
`demoScopeCommitment`, and read the profile from it. The service activation (`prepareDemoServiceActivation`,
`prepareDemoServiceActivationFor`) and the host daemon, whose configuration is one derived from the step's, now take the
step's projection as an argument, so the derived configuration's profile is the exact plan's and is not re-read. The guest alias
(`mkGuestAliasSpec`, `guestShareRestoreCommand`, the alias probe description, the provider mount in `demoDeployImage`, the
deploy-kind Docker-host data path, and `hostClusterStateDirectory`) renders from `scopeGuestAliasTarget`, and the node-readback
diagnostics (`durableReadbackDiagnostics`) from `scopeInNodePath` (carried to the assertion by `CaseEnv`); `Commands.hs` names
neither `durableDockerHostPath` nor the in-node literal. `clusterProfileOf` stays exported from `HostBootstrapDemo.Config`, next to
`RunProfile`, because `ConfigSpec` and `CommandsSpec` assert it and `ClusterConfig` builds the projection from it; the guard is
scoped to `Commands.hs`. New `CommandsSpec` cases: "the authoring-time projection is the digest-checked projection of the same
configuration", "no demo consumer reads the run profile or a durable path outside the projection", and "the node readback
diagnostics render from the supplied in-node path". The demo suite passed 331 of 331; `fourmolu` and `hlint` are clean on the changed
files apart from `hlint` hints in test code this slice did not touch.

Dated evidence, 2026-12-08, fourth slice (the host durable root decision, recorded in [the rationale](rationale.md)): the
authority for a host-frame filesystem effect is the project root its frame runs in, the canonical root the plan admits for a
forward step, and the process working directory for a reverse callback, which holds no root; the projection's
`scopeHostDurableRoot` is the configuration's claim about the same directory and is never the path an effect uses.
`demo/src/HostBootstrapDemo/ClusterConfig.hs` gained `requireHostDurableRoot`, which canonicalises the frame root's profile
durable path and the projection's claim, refuses before any directory is created when they differ, and on agreement returns
`ensureProfileDataPath` of the frame root (the path the plan's share and provider descriptions are built from).
`runVmUp`, `runCopySource`, `runDirectProviderReservation`, `withHostAcceleratorExposure`, and the guest-alias and provider
reverse callbacks (through the new `withAuthoredHostDurableRoot`, which turns a refusal into `TeardownFailed`) call it, and
`Commands.hs` names `ensureProfileDataPath` nowhere. New cases: `ClusterConfigSpec` "the host durable root is the frame's
project root, refused when the configuration names another" (agreement creates `.data`, a differing root refuses and creates
nothing), and the `CommandsSpec` guard "no demo consumer reads the run profile or a durable path outside the projection" gained
the `ensureProfileDataPath` absence. The demo suite passed 332 of 332. The live `10/10` matrix is not claimed here; Sprint 24.83
owns it.

#### Remaining Work

None.

### Sprint 24.70: The demo's image push consumes plan-indexed registry readiness [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Readiness.hs`, `demo/src/HostBootstrapDemo/Commands.hs`,
`core/hostbootstrap-core/test/ReadinessSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrap.Readiness`, `HostBootstrapDemo.Commands` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. The Docker-daemon half was split into
[Sprint 24.84](#sprint-2484-the-in-vm-docker-daemon-is-a-planned-resource-and-the-image-build-consumes-its-ready-done)
because it declares a new plan node and splits the guest bootstrap.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

Development-plan standards § CC mint `Ready` only through the polling transition over a plan-registered
probe. The demo sequenced its image push behind a non-authorizing registry `ObservedReady` observation. This sprint moves
the push onto a plan-indexed `Ready` for the plan's own registry resource, and gives the demo the one kind-checked probe
mint that needs. The in-VM image build (`buildProjectImage`) behind `ObservedReady DockerDaemon` is Sprint 24.84, because
the demo plan declares no Docker resource for a probe to name. The guest alias is outside this sprint:
`runExactVmShare` already runs the durable-share mount probe (`awaitDurableShareMounted`) as the share probe
`reconcileNodeGuestAlias` consumes, and the WSL2-only compatibility alias step (reconcileShippedDurableAlias) is deleted,
not retyped, by [the Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md).

#### Deliverables

- `HostBootstrap.Readiness` exports `withPlanProbe`, the kind-checked mint: the closed `BackendProbeKey` fixes the resource
  family and readiness type, the `PlannedResource` fixes scope, plan, and resource identity, and only `awaitPlanReady`
  returns a `Ready`.
- `pushImageAction` names the plan's registry resource from its own execution (`withNodeResourceOfKind` over
  `RegistryResourceKind` and the `deploy-registry` operation key), mints a `RegistryServingProbe` for it, and mints
  its `Ready` through `awaitPlanReady`.
- `awaitBlobRoute` requires that `Ready scope planId registryId RegistryResource RegistryReady`, so the route proof cannot
  run against an observation made for another plan or resource, and no `ObservedReady` value gates the push.
- The demo-local registry observation tag is deleted.

#### Validation

Under `cabal test hostbootstrap-core-test --test-options='-p ReadinessSpec'` from `core/` and
`cabal test hostbootstrap-demo-test` from `demo/`.

Dated evidence, 2026-12-08, decisions recorded in [the rationale](rationale.md). The probe mint was not the obstacle the
earlier blocked note named: `withBackendProbe` is already kind-checked by its GADT key and by the `PlannedResource` it takes, so the
smallest sound design re-exports it, specialized to `HostConfig`, as `withPlanProbe` (the kernel module and its compile-fail
import stay hidden). The registry needs no new plan declaration: the demo plan already contains the `deploy-registry` node, and
`push-image` follows it in the same plan prefix, so `withNodeResourceOfKind` resolves the registry as a planned resource of its
own execution. The probe is not registered in the plan dependency snapshot through `planDependencyProbe`, because that registers
against a `Managed` resource handle and no demo-reachable path produces one for the registry; the demo tracks no generation of
the registry, so its probe reports the first generation, and the resulting `Ready` is a polling witness, not a precondition-set
member. That registration is core work this sprint does not pretend to do; it is
[Sprint 24.85](#sprint-2485-the-registry-deployment-has-a-prepared-acquisition-and-a-generation-checked-readiness-done). Core: `ReadinessSpec`
gained "the public probe mint is the kind-checked kernel mint and yields only the polling transition's Ready" (37 of 37), and the
`HostBootstrap.Readiness` entry in `core/hostbootstrap-core/test/SealedExportInventory.hs` adds `withPlanProbe`. Demo:
`CommandsSpec` gained "the image push consumes a plan-indexed registry Ready minted for the plan's registry resource" (the push
body names the three stages and no `ObservedReady`, `awaitBlobRoute` requires the plan-indexed `Ready`, and the key the push
names is an admitted `deploy-registry` node's operation key on the Linux CPU and Windows plans). The demo suite passed 334 of
334. The live `10/10` matrix is owed to Sprint 24.83.

#### Remaining Work

None.

### Sprint 24.71: The Direct lane releases its cluster through the authenticated reverse child [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/app/Main.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `Main` (2; cap 3)
**Sprint budget**: no new named contract; at most 200 production Haskell lines, most of them deletions.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/hostbootstrap_core_library.md`,
`documents/engineering/authoring_project_binaries.md`, `documents/operations/demo_runbook.md`

#### Objective

Development-plan standards § P: a project adds no command, and the one internal marker a binary recognizes
before its parser is core's; a second is a per-project verb. The demo's `main` intercepts
--hostbootstrap-direct-cluster-release-v1 PROFILE before `runHostBootstrapCLI` and routes it to
runDirectClusterReleaseChild, because the Direct lane's `deploy-kind` node declares its own reverse
(demoDirectClusterReverseAt) that re-enters the project image with that marker. The authenticated reverse
child already releases a callback-free core-managed cluster in its own frame (Sprint 24.40). This sprint makes
the Direct lane use it and deletes the demo's entry.

#### Deliverables

- The Direct lane's `deploy-kind` node declares no reverse of its own, so `project down`, `project destroy`,
  and the Harness reverse release its exposure and retained nvkind cluster through `runCoreManagedReverse` in
  the authenticated Direct container frame.
- The Direct Harness data-root permission restoration runs as a reverse step inside that frame after the
  cluster release.
- `Main` passes every argv to `runHostBootstrapCLI`; runDirectClusterReleaseChild,
  demoDirectClusterReverseAt, directClusterReleaseArgs, and clusterProfileArgument are deleted.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: a `CommandsSpec` case that the Direct `deploy-kind`
step declares no `reversedBy`, a scoped guard that `demo/` names no --hostbootstrap-direct-cluster-release-v1,
and the updated pinned `Main` installation hash. Then the demo host-static gate. The live Direct reverse is
confirmed on the Direct lane's own hardware by the NVIDIA acceptance.

Dated evidence, 2026-12-08: `demo/src/HostBootstrapDemo/Commands.hs` no longer declares `reversedBy` on the Direct `deploy-kind` node,
so `project down`, `project destroy`, and the Harness reverse release its exposure and retained nvkind cluster through
`runCoreManagedReverse` in the authenticated Direct container frame. demoDirectClusterReverseAt, directClusterReleaseArgs,
clusterProfileArgument, runDirectClusterReleaseChild, and their exports are deleted, and `demo/app/Main.hs` passes every argv
to `runHostBootstrapCLI` with no `getArgs` match. The Harness data-root permission restoration is now `demoDirectDataRootReverse`,
the reverse of a new `direct-data-root` project node that precedes `deploy-kind` in the Direct container frame, so the frame's
reverse order runs it after the core-managed cluster release; `foldDemoOperationRole` classifies it as the `provider` role (the
Direct plan is now `provider` x4, `cluster`, `workload` x4, `assertion`, `service`). Production returns released without touching
its durable root. `CommandsSpec` gained "the Direct deploy-kind node declares no reverse and its release is the authenticated reverse
child's" (the plan's `deploy-kind` has no `Step.stepReverse` and `direct-data-root` has exactly one), "demo declares no second
internal argv marker and no project-image re-entry for the cluster release" (the scoped guard over `demo/src/HostBootstrapDemo/Commands.hs`
and `demo/app/Main.hs`), and "the Direct Harness data-root reverse releases Production without touching a root and refuses nothing"; the
two source-text cases that pinned the deleted entry were rewritten, and the Direct step-kind list and role partition cases now include
the new node. The demo suite passed 296 of 296; `fourmolu` and `hlint` are clean on the changed files. The pinned `Main` projector
installation hash named above has no pin in the test tree at this revision (its only record is the Sprint 24.19 evidence), so there was
nothing to update. The live Direct reverse remains confirmed only by the NVIDIA acceptance on its own hardware.

#### Remaining Work

None.

### Sprint 24.72: The demo's registry proof observes the registry it names [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
`demo/test/ClusterConfigSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract; at most 300 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/network_reachability.md`,
`documents/engineering/in_cluster_registry.md`

#### Objective

The demo's blob-route observation records runtime facts only in its status and in whether a `Location` was
issued: parseBlobRouteAnswer copies the service, port, runtime identity, and revision from the plan and
assigns any `Location` the store's scope by assumption. The live gate never pulls the pushed image back through
the resolved registry exposure, before or after a registry pod restart, and has no repeated-push case. This
sprint makes the observation and the persistence proof observe the registry they name. Sprint 24.52's argv
rewrite of `assertRegistrySurvivesRestart` comes first.

#### Deliverables

- parseBlobRouteAnswer takes the service, port, and runtime identity from the resolved exposure the probe
  dialled, not from the plan, and derives a redirect's scope from the observed `Location` authority, refusing
  a `Location` whose authority is not `endpointAuthority (registryPlanStore plan)`.
- The registry-persistence case pulls the pushed image by digest at the target the plan's registry exposure intent
  declares before and after the registry pod restart and compares the pulled digest with the pushed one. The assertion
  phase holds no step execution, so it cannot hold a relay-resolved exposure ([the rationale](rationale.md)).
- A repeated push of the same image settles without a new upload and leaves one tag pointing at the same
  digest.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: `CommandsSpec` cases that parseBlobRouteAnswer
refuses a `Location` with a foreign authority, admits one at the store authority with the store's scope, and
copies identity from the given exposure; and argv cases for the pull-by-digest assertion before and after the
restart. Then the demo host-static gate, and the live `10/10` matrix on the next acceptance run showing the
pulled digests equal to the pushed one.

2026-12-08: the first deliverable was already satisfied by Sprint 21's `blobRouteObservation`, which replaced the
demo's parseBlobRouteAnswer: `awaitBlobRoute` in `demo/src/HostBootstrapDemo/Commands.hs` runs a fresh
`withDemoResolvedExposure` inspection around the blob `HEAD`, the observation takes its service, port and runtime
identity from that `ResolvedExposure` and only the status and the `Location` authority from the answer, and
`settleBlobRoute` refuses a redirect to a foreign authority. Its cases are the `RegistryPlanSpec` ones in
`core/hostbootstrap-core/test/RegistryPlanSpec.hs` (a foreign-authority redirect refused, the store authority
admitted, a second relay and a different port refused), so no `CommandsSpec` case is owed for it. This session
added to `demo/src/HostBootstrapDemo/Commands.hs`: `assertRegistrySurvivesRestart` now resolves the pushed tag to its
digest, requests the manifest by that digest, and reads the tag list before and after the registry pod restart,
requiring the same digest on both sides and exactly one tag (`registryManifestProbeArgs`, `registryTagsProbeArgs`,
`registryManifestDigest`, `registryTagList`, `registryPullVerdict`, `registryPullContinuity`); and `push-image` pushes
the image a second time through the same route, requiring the same reported digest and no layer upload
(`pushedDigestOf`, `repeatedPushVerdict`). `CommandsSpec` gained the cases "the registry pull proof resolves the tag,
pulls by that digest, and holds exactly one tag" and "a repeated push settles without an upload and at the same
digest". `cabal build hostbootstrap-demo-test exe:hostbootstrap-demo` from `demo/` is warning-free and the demo test
binary passed 301 of 301.

Dated evidence, 2026-12-08, the assertion-authority decision recorded in [the rationale](rationale.md): the assertion phase
does not receive or mint a resolved exposure. A `ResolvedExposure` is one execution's runtime relay inspection, and the harness
opens assertions with a phase and a variant identity only, so no sound path hands it one; the pull dials the target the plan's
registry exposure intent declares, which is the node and NodePort the cluster config was rendered with, and the by-digest
manifest request and tag list on that authority are the registry-protocol pull. New `ClusterConfigSpec` case "the registry
persistence assertion dials the target its registry exposure intent declares" (the rendered registry intent's target host is the
control-plane node of the plan-owned cluster and `registryManifestUrl` and `registryTagsUrl` dial exactly that authority). The
demo suite passed 335 of 335. The live `10/10` matrix, showing the pulled digests equal to the pushed one and the repeated push
settling without an upload (the `docker push` output markers are unobserved on a live registry), is owed to Sprint 24.83.

#### Remaining Work

None.

### Sprint 24.73: The demo's leaf service and daemon configs carry the leaf's own slice [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/src/HostBootstrapDemo/ClusterConfig.hs`, `demo/test/ClusterConfigSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config`, `HostBootstrapDemo.ClusterConfig` (3; cap 3)
**Sprint budget**: no new named contract; at most 200 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/dhall_topology.md`, `documents/engineering/config_generation.md`

#### Objective

The leaf `<project>.dhall` the demo delivers to a service pod (the chart's `serviceConfig` value) and to the
accelerator daemon (`acceleratorDaemonManifest`) is the full demo `ProjectConfig` with an adjusted context: it
carries the parent's raw resource envelope, host Dockerfile, and deploy section, and not the cluster slice the
plan computed for that leaf. `service run` authority does not depend on that file, because it decodes only the
narrowed role wire. This sprint makes the delivered leaf carry its own slice and states, in the one projection
that builds it, which parent fields a leaf keeps.

#### Deliverables

- `projectConfigForServiceContext` and the daemon projections set the leaf's `resources` from the cluster partition, not
  the parent's envelope: the web leaf carries the per-replica request of the web workload the partition admitted, and the
  accelerator daemon leaf, which the shape declares no workload for, carries the cluster slice ([the rationale](rationale.md)).
- That projection is the one place that decides which parent fields a leaf keeps; its Haddock lists them and
  states that `service run` authority comes only from the narrowed role wire.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: a `ClusterConfigSpec` case that the delivered service and
daemon leaf configs carry the sized resources of their leaf, not the parent's envelope; and a `CommandsSpec` assertion
that the chart's service ConfigMap carries those rendered bytes. Then the demo host-static gate.

2026-12-08: the second deliverable landed. `projectConfigFromContext` in `demo/src/HostBootstrapDemo/Config.hs` is the
one projection both leaf projections call (`projectConfigForServiceContext` and the accelerator daemon's), and its
Haddock now lists the parent fields a derived frame keeps (`dockerfile`, `resources`, `deploy`, `message`,
`runProfile`, `webServiceConfig`, `acceleratorServiceConfig`), says the `context` is the one field replaced, and states
that `service run` authority comes only from the narrowed role wire. `cabal build hostbootstrap-demo-test
exe:hostbootstrap-demo` from `demo/` is warning-free.

Dated evidence, 2026-12-08, the leaf-sizing decision recorded in [the rationale](rationale.md): a leaf is sized by the
request the partition admitted for it, not by a nested partition. `demo/src/HostBootstrapDemo/ClusterConfig.hs` gained
`demoWebReplicaResources`, a constant built from the same three per-replica quantities `demoClusterBudgetShape` builds its web
workload from (1 CPU, 1 GiB, 1 GiB), and `demoDaemonLeafResources`, the cluster slice of the parent configuration's
partition for the daemon, which the shape declares no workload for. `demo/src/HostBootstrapDemo/Config.hs` gained
`projectLeafConfigFromContext`, `projectConfigFromContext` with `resources` replaced, and the one Haddock there lists the
fields a leaf keeps; `projectConfigFromContext` itself is unchanged, so the VM and container frames, which are not leaves,
keep the parent's whole envelope and the existing case "child projections preserve project settings and narrow authority"
stands. `projectConfigForServiceContext`, the cluster daemon in `deployAcceleratorDaemonAction`, and the host daemon in
`startHostAcceleratorDaemonAction` call it. New `ClusterConfigSpec` case "a leaf config carries the leaf's own sized
resources, not the parent's envelope" (the decoded delivered service config carries the replica request and the shape's web
workload equals it; the daemon leaf carries the 5 CPU, 9 GiB, 78 GiB slice of the default 6 CPU, 10 GiB, 80 GiB envelope),
and the "service ConfigMaps derive the actual parent topology and frame" case in `CommandsSpec` gained the assertion that the
delivered service config carries the replica request and not the parent's `10GiB`. The demo suite passed 333 of 333.

#### Remaining Work

None.

### Sprint 24.74: Installed signing seeds are pair-checked, durable, and owner-only [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Identity/Install.hs`,
`core/hostbootstrap-core/test/IdentityInstallSpec.hs`
**Substrates**: none
**Contracts checked**: `documents/architecture/binary_context_config.md`

#### Objective

`HostBootstrap.Identity.Install` is the private installation entry Sprint 24.26 has the thin builder invoke
after copying a stable project binary; it installs or validates the handoff, build, and activation identities.
`validateInstalledIdentity` is the identity gate before every non-dry-run `project up`. Its key-pair refusals
stop an operator from running with a public half that does not belong to the retained secret. The handoff,
build, and activation seeds are readable by the owner alone on POSIX hosts, survive a crash once published, and a
publication that fails reports its own cause; a retained seed with wider access is refused rather than kept.

Owner-only access on Windows is a different mechanism that only a Windows host can compile and exercise: a protected
owner-only DACL with no inherited entries on each new secret, and the refusal of a retained seed whose DACL grants
access to any principal other than the owner, SYSTEM, and Administrators. Under the one-machine rule (§ II) that work
is [Sprint 28.11](phase-28-windows-and-wsl2-substrate.md#sprint-2811-installed-signing-seeds-are-owner-only-on-windows-planned)
of the [Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), and this sprint closes on the one
POSIX machine that runs its gate.

#### Deliverables

- `validateInstalledIdentity` refuses: a handoff pair mismatch ("installed handoff key pair does not match at
  <path>.handoff.pub"); an activation pair mismatch; and an unreadable or malformed `.handoff.key`,
  `.handoff.pub`, `.activation.key`, or `.activation.pub`. It writes nothing.
- `provisionInstalledIdentity` refuses a malformed retained `.build.key` and a malformed retained
  `.activation.key` with "invalid installed key at <path>".
- `publishNoReplace` catches only synchronous `IOException`s from `linkNoReplace`, so an asynchronous exception
  (`UserInterrupt`, `ThreadKilled`) aborts the install. When the link fails and the destination is still absent,
  `ensureSecret`, `ensurePublic`, and `ensureActivationPublic` return a `Left` carrying the link error rather
  than a later "failed to read ... does not exist".
- The temporary is fsynced before it is linked and its directory is fsynced after (on Windows the shared
  publication primitives flush the file's buffers instead), so a crash cannot leave a published, empty or
  truncated key.
- On POSIX, each new secret is published with mode 0600, set explicitly rather than inherited from the temporary
  file's default.
- The secret loaders refuse a retained seed whose POSIX mode grants any group or other bit
  (`mode .&. 0o077 /= 0`).

#### Validation

The `IdentityInstallSpec` and `AuthoritySpec` counts recorded below were observed on a POSIX host.
`IdentityInstallSpec` gains these cases.
After provisioning, `validateInstalledIdentity` is called directly with `.handoff.pub` overwritten by another
valid key, then with `.activation.pub` overwritten the same way, and each case asserts its exact mismatch
message. Each of the four handoff/activation files is truncated and then deleted, with the exact message
asserted each time. "read-only validation refuses a missing build identity" also asserts that `.build.key` is
still absent afterwards, and "refuses a mismatched retained handoff pair" uses the needle "handoff key pair does
not match". A malformed `.build.key` and a malformed `.activation.key` are presented to
`provisionInstalledIdentity`. A case drives the publication path with a link step that throws an
`IOException` (the link action is a parameter of the module-internal publisher, supplied by the test through
the module's test export) and asserts the `Left` carries that error's text and the destination is absent. On
POSIX, the mode of all three secrets is asserted to be exactly 0600 after provisioning, and a retained seed
chmod-ed to 0640, which grants the group read, is refused by both provisioning and validation.

Dated evidence, 2026-12-04 (`core/hostbootstrap-core/src/HostBootstrap/Identity/Install.hs`, `IdentityInstallSpec` 10 of 10): `publishNoReplace` catches only `IOException` from the link, fsyncs the temporary before linking and the directory after (`syncPublishedFile`, `syncPublishedParent`), and returns the link error; `ensureSecret`, `ensurePublic` and `ensureActivationPublic` return it as `Left` when the destination is still absent, asserted by a case that squats a directory on the secret's name. On POSIX each published file is set to 0600 explicitly (the old publication left 0644 secrets next to the test binary, found when a stale 0644 key was refused), and `provisionInstalledIdentity` and `validateInstalledIdentity` refuse a retained handoff, build or activation seed whose mode has any group or other bit, asserted by a case on a 0640 seed (`IdentityInstallSpec` 11 of 11). A case now writes a malformed file over each of the five identity files in turn and over a missing one, asserts `validateInstalledIdentity` refuses each and rewrites nothing (`IdentityInstallSpec` 12 of 12). This host is POSIX, so the protected owner-only DACL on new secrets and the refusal of a wider DACL were not written here; they are Sprint 28.11 of the Windows and WSL2 acceptance phase.

Dated evidence, 2026-12-08: the remaining POSIX work landed in `core/hostbootstrap-core/src/HostBootstrap/Identity/Install.hs` and
`core/hostbootstrap-core/test/IdentityInstallSpec.hs` (17 of 17). `publishNoReplaceWith` is the module's test export of the
publisher with its link step supplied (`publishNoReplace` passes `linkNoReplace`), and it is the one core export this
sprint adds (pinned in `core/hostbootstrap-core/test/SealedExportInventory.hs`). New cases: "validation names a
handoff pair mismatch and an activation pair mismatch exactly and writes nothing" (direct `validateInstalledIdentity`
with each `.pub` overwritten by another valid key, the exact message asserted, the overwritten file left as found);
"validation names each truncated or deleted handoff and activation file exactly" (all four files, exact text, the
activation deletions by prefix because the OS words the cause); "provisioning refuses a malformed retained build seed
and a malformed retained activation seed" (`invalid installed key at <path>`); "a link step that throws an IOException
reports its text and leaves the destination absent" and "an asynchronous exception from the link step aborts the
install and leaves nothing behind" (`UserInterrupt` escapes, no temporary left). "refuses a mismatched retained
handoff pair" now uses the needle "handoff key pair does not match", and "read-only validation refuses a missing
build identity" asserts `.build.key` is still absent. `AuthoritySpec` passed 417 of 417 with the export pinned.

#### Remaining Work

None.

### Sprint 24.75: Harness scope spellings are one projection pair [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown/Internal.hs`, `core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`
**Production modules**: `HostBootstrap.Handoff`, `HostBootstrap.Command.Child.Reverse`,
`HostBootstrap.Teardown.Internal` (3; cap 3)
**Sprint budget**: two pure functions replacing two private ones and no new behaviour; at most 60 production
Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

The signed handoff spelling of a lifecycle scope (`Production`, `Harness <run>`) and the stable mode spelling
(`production`, `harness:<run>`) convert through one exposed, unit-tested pair, so the reverse child and the
recovery binding check cannot drift apart.

#### Deliverables

- `HostBootstrap.Handoff` exports `stableScopeFromHandoffScope :: Text -> Either Text Text`, mapping
  `Production` to `production` and `Harness <run>` with a non-empty run to `harness:<run>`, and refusing any
  other text with "reverse child: the authenticated handoff carries an unknown lifecycle scope".
- It exports `handoffScopeFromStableScope :: Text -> Text`, the inverse on those two shapes, returning any
  other text unchanged.
- `recoveryProfileName` in `HostBootstrap.Command.Child.Reverse` is `stableScopeFromHandoffScope` over the
  binding's `handoffScope`, and the "the recovery offer scope differs" check in `validateOffer` in
  `HostBootstrap.Teardown.Internal` compares through `handoffScopeFromStableScope`; neither module keeps its
  own spelling arms.

#### Validation

The `HandoffSpec` cases named in Remaining Work exist and pass, the existing `TeardownSpec` and `HandoffSpec`
source guards are retargeted to the shared names, and `cabal test all` from `core/` passes.

Dated evidence, 2026-12-04: `HostBootstrap.Handoff` exports `stableScopeFromHandoffScope` and `handoffScopeFromStableScope`;
`recoveryProfileNameKernel` is `stableScopeFromHandoffScope`, `childProfileName` in `HostBootstrap.ProjectPlan.Construct` maps
the same function's refusal to its own typed error, and no module keeps its own `Production` or `Harness ` spelling arms for
this conversion. `HandoffSpec` asserts the two valid spellings, the two refusals, the inverse, and the round trip; the
`SealedExportInventory` pin lists the two exports. The sealed-facade, recovery-profile and new groups passed (53 of 53). The
`core/hostbootstrap-core/internal/reverse-descent/HostBootstrap/Teardown/Preparation.hs` scope-tag comparison, which already takes its tags as arguments, is unchanged. The same full host static gate passed after it (core 5,878).

#### Remaining Work

None.

### Sprint 24.76: The accelerator ingress is published only on a lane that runs a daemon [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Config.hs`, `demo/src/HostBootstrapDemo/ClusterConfig.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/ClusterConfigSpec.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/accelerator_daemon.md`, `documents/operations/demo_runbook.md`

#### Objective

`acceleratorPlacementForContext` in `Config.hs` derives the accelerator placement from the binary context
alone and returns `HostResidentDaemon` for every context that is neither the explicit Linux GPU container nor
beneath an Incus VM. A `windows-cpu` WSL2 context therefore selects `HostResidentDaemon` although its chain
carries no accelerator step and `acceleratorBackendForSubstrate` refuses the substrate: `exposureIntents` in
`ClusterConfig.hs` keeps the `accelerator` intent for `(KindDriver, HostResidentDaemon)`, the chart values
render the host-daemon `NodePort` accelerator Service, and the relay publishes a loopback accelerator listener
that nothing serves. This sprint makes the placement follow the lane, so a lane without an accelerator daemon
publishes no accelerator ingress.

#### Deliverables

- `acceleratorPlacementForContext` takes the lane's `Substrate` with the context and returns
  `Maybe AcceleratorDaemonPlacement`: `Nothing` exactly when `acceleratorBackendForSubstrate` refuses the
  substrate (`windows-cpu`), and otherwise `Just` the placement the context selects.
- `exposureIntents` keeps the `accelerator` intent only for `KindDriver` with `Just HostResidentDaemon`;
  `renderExactClusterConfig` and `verifyExactClusterConfig` receive the placement rather than recomputing it.
- `acceleratorHelmValuesForContext` and the rendered chart values give a lane with no daemon a `ClusterIP`
  accelerator Service with no `nodePort`, so no host-reachable accelerator port exists on that lane.
- The placement call sites in `Commands.hs` take the substrate from the resolved host configuration
  (`hcSubstrate`); none recomputes the placement from the context alone.

#### Validation

The sprint closes when these cases exist and pass under `cabal test hostbootstrap-demo-test` from `demo/`,
with the demo host-static gate:

- `ClusterConfigSpec`: a `windows-cpu` Kind render carries no `accelerator` exposure intent, an Apple Silicon
  and a `windows-gpu` Kind render each carry it, and the Incus `linux-cpu` render carries none.
- `CommandsSpec`: the `windows-cpu` chart values set `service.accelerator.type` to `ClusterIP` and carry no
  `service.accelerator.nodePort`, while the `windows-gpu` values keep `NodePort` 30081; the existing
  "windows-cpu has no accelerator worker or host-daemon hook" case still passes.

2026-12-08: `cabal build hostbootstrap-demo-test exe:hostbootstrap-demo` from `demo/` is warning-free and the demo test
binary passed 303 of 303. `acceleratorPlacementForContext` in `demo/src/HostBootstrapDemo/Config.hs` now takes the
lane's `Substrate` and returns `Maybe AcceleratorDaemonPlacement`, `Nothing` for `windows-cpu`. `exposureIntents`,
`renderExactClusterConfig`, `verifyExactClusterConfig`, and `withExactPlanOwnedClusterConfig` in
`demo/src/HostBootstrapDemo/ClusterConfig.hs` receive the placement and keep the `accelerator` intent only for
`(KindDriver, Just HostResidentDaemon)`. In `demo/src/HostBootstrapDemo/Commands.hs`, `chartValues`,
`acceleratorHelmValuesForContext`, and `declaredChartStep` take the substrate, and a lane with no daemon renders the
`ClusterIP` Service through `acceleratorIngressFor`; `deployKindAction` and `deployChartAction` read it from
`hcSubstrate`, and the chain builders (`demoChainFor`, `demoForwardChildPlan` and the stack functions they call) carry
the `Substrate` they were already given by `demo/app/Main.hs`, so the chain's declared chart-values digest and the
action's rendered values use the same placement. Cases: "the accelerator exposure intent follows the lane's daemon
placement" in `demo/test/ClusterConfigSpec.hs` and "a lane with no accelerator daemon renders a ClusterIP accelerator
Service with no node port" in `demo/test/CommandsSpec.hs`, which also asserts that the placement is absent exactly
where `acceleratorBackendForSubstrate` refuses the substrate across all five substrates. The sprint touched four
production modules (`Config`, `ClusterConfig`, `Commands`, and `demo/app/Main.hs`, whose one-line change passes the
substrate to `demoForwardChildPlan`), one over the three-module cap, because the chain declaration and the cluster and chart
actions had to agree on the placement; the change is under 100 production lines. The live `windows-cpu` run, showing
no loopback accelerator listener, belongs to the Windows acceptance phase.

#### Remaining Work

None.

### Sprint 24.77: The retained cluster release takes the retained-cluster projection [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Command`,
`HostBootstrap.Command.Child.Reverse` (3; cap 3)
**Sprint budget**: no new named contract; at most 60 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`, `documents/architecture/durable_state.md`

#### Objective

`releaseRetainedCluster :: HostConfig -> ClusterPlan -> IO (Either ReconcileError ())` in `Cluster/Backend.hs`
receives the whole `ClusterPlan`, including its `dataPath` durable root, although the cluster lifecycle phase
gives its body a retained-cluster projection that carries only the cluster name, the declared node names, the
state directory, and the kubeconfig path. This sprint narrows the exported signature to that projection, so no
cluster release receives a durable root. Its callers are `releaseRetainedClusterLifecycle` in `Command.hs` and
`runCoreManagedReverse` in `Command/Child/Reverse.hs`; it follows Sprint 24.71, which deletes the demo's own
caller, runDirectClusterReleaseChild.

#### Deliverables

- `releaseRetainedCluster` takes the typed `HostConfig` and the retained-cluster projection from
  `Cluster/Lifecycle.hs`, and nothing else: no `ClusterPlan` and no durable root.
- `releaseRetainedClusterLifecycle` in `Command.hs` and `runCoreManagedReverse` in `Command/Child/Reverse.hs`
  build the projection from their `ClusterPlan` at the call site.

#### Validation

The sprint closes when the existing `ClusterBackendSpec` retained-reverse and relay-first cases pass against
the projection signature, a `ClusterBackendSpec` source guard asserts that `releaseRetainedCluster`'s signature
in `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs` names no `ClusterPlan`, and `cabal test all` passes from `core/` and from `demo/`.

Dated evidence, 2026-12-04: `releaseRetainedCluster` takes `HostConfig` and the `RetainedClusterProjection` and no `ClusterPlan`;
`releaseRetainedClusterFenced` builds the projection from its admitted cluster, and the bare, lifecycle and demo callers build it
at the call site. The `ClusterBackendSpec` retained-reverse and relay-first cases run over the projection signature and a source
guard asserts the exported signature names no `ClusterPlan`. The core test suite's cluster-backend, retained and projection
groups passed (227 of 227). The full host static gate then passed on 2026-12-04 (core 5,878 tests, `check_code` clean, Python coverage 100%) after the demo's reverse-order source guard was retargeted to the projection call spellings (demo 190 of 190).

#### Remaining Work

None.

### Sprint 24.80: Confirm root cluster cleanup on the live Linux substrate [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `demo/`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/cluster_lifecycle.md`, `documents/engineering/testing.md`

#### Objective

Confirm the root-local prepared cluster and chart cleanup against an owned live cluster and its real tools.

#### Deliverables

- Verify Down and Destroy release only the exact owned cluster and do not repeat a completed release.
- Verify absent chart ownership is retained, corrupt ownership refuses, and failed Up unwinds a reached
  owned cluster without bypassing the prepared gate.
- Record the actual substrate, commands, observed ownership and resource state, and cleanup of the fixture.

#### Validation

Run the declared live Linux substrate gate and the host static gate; use a dedicated owned cluster and the
real provider tools, not executables substituted on `PATH`.

2026-12-16 to 2026-12-17, on the dedicated linux-cpu guest (x86_64 Ubuntu 24.04.5 with nested KVM and Incus, 10 CPU, 23 GiB of memory and
214 GiB of disk, so the declared 80 GiB storage budget fits), with the real Incus, Docker, Kind, Helm and kubectl and nothing substituted on
`PATH`, over the landed checkout: `project down` released the cluster and the registry, left their records `released` and left no Kind
cluster or container on the guest; the `project up` after it acquired both again and the second `project down` released them again;
`project destroy` after that exited 0 in 45 seconds with every record `released` except the daemon's, which is preserved by design
(Sprint 24.101 records the sequence). The declared gate, `test run --gate worked-demo all`, then passed 10 of 10 in 5 h 42 min and left the
guest without a virtual machine, container or Kind cluster (Sprint 24.118 records it beside the host static gate legs over the same
checkout).

2026-12-18 preflight on matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS: the standalone
documentation check passed for the foundation and demo, the recorded evidence digests for phases 1–23
matched the checkout, and both Python legs of the host static gate passed. The Python suite passed
463 cases. The focused `CLISpec` selection passed all three cases for absent chart ownership, corrupt
chart ownership, and failed-Up cleanup without cluster ownership. The dedicated Linux CPU guest
started with no nested instances, running containers, or Kind clusters.

2026-12-18, native x86_64 Ubuntu 24.04.5 Linux CPU guest with GHC 9.12.4, Docker 29.1.3, Kind 0.32.0,
kubectl 1.36.1, and Helm 4.3.1. A disposable copy of the core CLI test component ran three selected
live fixtures against the same production source. The absent chart case passed: real Helm confirmed its
release was present before Destroy, the operation recorded `ObservedForeign`, and the repeated Destroy
opened no new reverse session. The corrupt chart run exited with the expected chart refusal and removed the
cluster, so it failed the fixture's check that Helm remained observable. The failed-Up run reached a
ready cluster, returned the injected failure, and removed the cluster before fixture cleanup. Its terminal
journal assertion failed. The selected run passed one of three cases, and the guest had no remaining
Kind cluster or container.

The two-case repair selection passed in 82.94 seconds. The fresh confirmation ran from the guest's
`core/` with
`HOSTBOOTSTRAP_PHASE24_LIVE=1 cabal test --offline hostbootstrap-core-test --test-show-details=direct --test-option="--pattern=/live owned root cluster/||/live failed root up/"`.
All three cases passed in 123.35 seconds. The corrupt chart refusal left the Helm release queryable with
the fixture's cluster retained, and failed Up left a terminal `Released` operation for the cluster under
its prepared journal session. Kind and Docker reported no remaining fixture cluster or container, and
Incus reported no nested instance. The repaired fixture ran in the guest copy only. The final composite
gate remains part of Sprint 24.108.

#### Remaining Work

None.

### Sprint 24.81: Demo source checks use the demo project [Done]

**Status**: Done
**Implementation**: `demo/test/Spec.hs`, `demo/test/CommandsSpec.hs`, `demo/test/PackageSpec.hs`,
`demo/test/SourceGuard.hs`, `demo/hostbootstrap-demo.cabal`, `demo/src/HostBootstrapDemo/Commands.hs`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`, `documents/engineering/code_check_doctrine.md`

#### Objective

Prove the consumer's conformance to the shared Haskell source, package, and launch rules.

#### Deliverables

- The demo suite verifies its declared Cabal sources and components, warning policy, and suite
  conventions. Its formatter covers the demo's `src`, `app`, and `test` roots. Its linter covers the
  demo library and app.
- Its source guard verifies the launch boundaries, the sealed detached launch, and the absence of
  duplicate pre-binary checks or command quoters in demo production code.
- The demo runs these checks and its Cabal tests from its own project. The authenticated derived
  build continues to run the demo's in-image `check-code`.

#### Validation

Run the targeted demo source guards, the demo style checks, and the complete host static gate.
Exercise a deliberately invalid consumer source in a test fixture to verify the consumer guard.

Dated evidence, 2026-12-08: `demo/test/PackageSpec.hs` holds the consumer-owned package guards over the demo's own
Cabal file and source tree, run from `demo/`: the executable and the test suite each declare exactly the modules on
disk, import the shared warnings stanza and add no weakening flag to it, the suite is `exitcode-stdio-1.0` with
`Spec.hs` as its entry, every `*Spec` module is imported and run by `demo/test/Spec.hs`, and no demo source carries an
`OPTIONS_GHC` or `OPTIONS` pragma. Its fixture group refuses a deliberately invalid consumer by name: a dropped
`-Werror`, a `-Wno-` flag in the common stanza or in a component, an undeclared source or test module, a declared
module with no file, a component that does not import the policy, and a suite module never run by the entry.
`demo/test/CommandsSpec.hs` holds the detached-process guards over `demo/src` and `demo/app` through the lexical
helpers in `demo/test/SourceGuard.hs`: no demo module names `close_fds`, `new_session`, `detach_console`,
`create_group`, or `delegate_ctlc`; only the accelerator worker session module spells `createProcess` or imports
`System.Process`; the host daemon launch goes through `withDetachedChild` and `hostAcceleratorDaemonLaunch`; no module
names checkHostMinimums, the retired quoter spellings, or a top-level definition whose name says it quotes; and a
fixture source that assembles its own launch is refused by the launch guard. The demo's `demoCheckCode` now runs the
formatter over `app`, `src`, and `test` (the linter stays on `app` and `src`), held by the case "the demo's check-code
formats app, src, and test and lints app and src"; `fourmolu --mode check app src test` and `hlint app src` run from
`demo/` are clean, after the four `test/compile-fail` fixtures and `demo/test/Spec.hs` were formatted. The demo suite
passed 320 of 320 cases. No Python file changed, so the Python legs were not re-run for this sprint.

#### Remaining Work

None.

### Sprint 24.82: Demo adoption checks exercise the published interfaces [Done]

**Status**: Done
**Implementation**: `demo/test/CommandsSpec.hs`, `demo/test/ConfigSpec.hs`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`, `documents/engineering/build_release.md`

#### Objective

Validate the worked application's use of reusable provider, toolchain, and harness contracts.

#### Deliverables

- `CommandsSpec` verifies that the demo's guest compiler pin agrees with the family pin and that its
  provider commands adopt the owned provider interfaces. The wall teardown uses the read-only
  presence projection, and release call sites use exact stored ownership evidence.
- Demo tests prove the consumer's test-config and case-registration shape through its own modules.

#### Validation

The demo suite requires its actual command and config sources. Run the pin, provider call,
wall projection, and harness adoption cases with the core package and the demo present, then run
the demo phase's declared gate for closure.

Dated evidence, 2026-12-08: `demo/test/CommandsSpec.hs` now holds five demo-owned adoption cases, each reading the
demo's actual `demo/src/HostBootstrapDemo/Commands.hs` or `demo/app/Main.hs` through the lexical helpers in
`demo/test/SourceGuard.hs`, beside the existing "the guest-bootstrap toolchain pin is the core compiler pin" and the
`ConfigSpec` test-config and matrix cases:

- "the guest compiler pin agrees with every readable spelling of the family pin" requires exactly one
  `PinnedToolchain` version literal in `Commands.hs` and equates it with `with-compiler` in `core/cabal.project` and
  `demo/cabal.project`, `GHC_VERSION` in `hostbootstrap/bootstrap.py`, and the `tested-with` fields of both Cabal files.
- "the teardown observes the global wall through the read-only presence projection" requires
  `checkHarnessHostArtifacts` to call `hostWallOwnershipPresent` once and to name no wall apply or restore and no
  protected-record mutator.
- "the demo's provider commands take their argument vectors from the owned provider interfaces" pins the only two
  provider-tool invocations (`Lima` over `statusVMArgs`, Wsl over wslShutdownArgs), refuses a literal vector after
  either, and requires the provider plans and retained-record operations to be used and not defined again in the demo.
- "the demo's release call sites take their authority from stored ownership evidence" pins the Incus provider branch
  to `runRetainedProviderDelete`, `runRetainedProviderReady` and `runRetainedProviderStop`, and the guest alias release
  to the shipped give-back transaction. The Lima and WSL2 provider branch (`planProviderStop`, `planProviderDelete`) and
  the WSL2 wall release (releaseDemoWslWall) still take their authority from the declared body, not a stored record;
  they are owned by Sprint 24.68 and are not claimed here.
- "the demo registers its suite and test configuration through the harness seams" requires the `projectSpec` wiring in
  `demo/app/Main.hs`, `demoTestSuite`'s registered cases to equal `demoCases` with unique ids, and `demoAssert` to
  dispatch each of them exactly once.

The demo suite passed 325 of 325 cases (`cabal build hostbootstrap-demo-test exe:hostbootstrap-demo` clean under
`-Werror`, then the test binary with `--hide-successes`); `fourmolu --mode check app src test` is clean from `demo/`.
The complete host static gate was not re-run for this sprint; the live demo gate stays owned by the phase gate.

#### Remaining Work

None.

### Sprint 24.83: Confirm the budget-partitioned cluster slice on live kind nodes [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs`, `demo/`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/resource_budgeting.md`, `documents/engineering/cluster_lifecycle.md`

#### Objective

The demo cluster step and the Bare cluster route take their slice from the execution-bound budget partition
([Sprint 24.67](#sprint-2467-the-demo-cluster-slice-comes-from-the-plan-indexed-budget-partition-done)), and the chart
preparer requires the matching workload binding ([Sprint 24.64](#sprint-2464-the-chart-preparer-requires-the-workload-and-partition-binding-done)).
No suite applies either slice to a real kind node, so the live behavior is unconfirmed.

#### Deliverables

- The demo's `10/10` matrix on a linux-cpu host, where the default 6 CPU, 10 GiB, 80 GiB envelope yields the 5 CPU,
  9 GiB, 78 GiB cluster slice and the chart's declared workload key and digest equal the derived ones (a mismatch
  surfaces as the chart binding refusal).
- The Bare `cluster-live` gate, where the whole 2 CPU, 2 GiB, 8 GiB envelope is the control plane's slice under the
  declared zero overhead and the single control-plane workload of 1 CPU, 1 GiB, and 1 GiB fits and reaches readiness.
- Record the actual substrate, commands, observed node resource limits (`docker inspect` of the kind nodes), and the
  cleanup of the fixture.

#### Validation

2026-12-12 to 2026-12-13, linux-cpu in an Incus guest with the declared storage: `test run all` was run repeatedly and
has not passed, so no result is claimed. Each run stopped bring-up on one defect, since repaired: a virtual package in
the guest package list ([Phase 1](phase-1-python-pre-binary-floor.md)); the image-build config carrying the Harness run
profile, which the runtime Production codec refused; demo sources that the image's `check-code` rejected as
unformatted; the provider-placed plan's share and cluster preparation
([Sprint 15.69](phase-15-host-providers-and-the-lift.md)); and the durable-share probe, which asked whether the
provider had a guest route by routing an empty command, which every route refuses, so no VM lane could pass
`core:copy-source`. `shareProbeRoutes` now asks it of the probe's real commands.
Further runs then stopped at the root's observation of the child-placed provider and at the guest alias's absent
record ([Sprint 15.69](phase-15-host-providers-and-the-lift.md)), and at `core:deploy-kind`, where Sprint 24.16's
100-millisecond probe deadline expired on a live observation. The intermediate frame held the same deadline over a
relayed read of its parent channel, abandoned the read, and took the late answer for the next request's. The owning
deadline is now 60 seconds (`providerProbeMicros`), and a seeded relay reads uninterruptibly, so no deadline leaves a
parent answer behind. The `HandoffSpec` case "an endpoint deadline never interrupts a relayed parent read part way"
and the sealed-facade and deadline cases passed, 54 in that selection.
The next run stopped at `core:deploy-kind` with a settlement refusal that hid the step's own error: the root's
preflight refused any `EffectBindingPending` gate, so a step that failed before its declared backend call could not
be settled as failed. A failed node with no resource to write now goes straight to the acknowledgement, which admits
only `StepObservedTerminal` from that phase. The `TeardownSpec` journal case covers it; `TeardownSpec`,
`SessionSpec` and `ProjectPlanSpec` passed, 441 cases.
With that error visible, `core:deploy-kind` refused `ClusterPackageMismatch`: `withExecutionOwnedCluster` looked for
the provider at its placed guest frame in the node's dependency prefix, which records the frame of the step that
launches it. It now reads the node's resource members, which carry placed frames. The `BudgetSpec` case "a cluster
node joins a provider placed in its own guest frame" passed.
The next run created the cluster and stopped when the root observed it: the request is answered in the guest VM,
which has no `kubectl`. The observation now runs in the cluster's own control-plane node when the frame has none
([rationale](rationale.md#a-provider-guest-reads-a-cluster-object-through-the-clusters-own-node)). The
`ClusterShippedSpec` "cluster object observation" group passed, 7 cases.
The next run deployed the object store and refused the registry node: the gate required a record of the object store,
whose node acquires none, and the chart node acquires none either. Both are now observed by their declared objects
([rationale](rationale.md#a-workload-with-no-managed-record-is-observed-by-its-declared-object-alone)). The registry
fixture carries an unrecorded object store; "a routed hosted registry record is acquired, released, and acquired
again over one store" failed with the live refusal before the change and passed after it.
The next run deployed the registry and pushed the image, then the chart node refused "the Production codec admits
only ProductionRun": a service or daemon leaf config carried the Harness run's profile, and the pod, the host daemon
and the activation read it with the Production codec. A service leaf now carries `ProductionRun`; nothing in a service
reads the profile. `demo/test/CommandsSpec.hs` "a Harness run's service leaf is readable by the Production codec"
passed, the demo suite 349 of 349.
The next run (2026-12-13) passed `pristine-bootstrap`, `web-build`, `e2e-tabs` and `registry-persistence` live, then
`durable-readback`'s same-run restart refused "resource settlement conflicts with its predecessor": the intermediate
destroy had released the cluster record, whose generation is a projection of its identity and cannot advance. A released
cluster record is now replaced at the same generation
([rationale](rationale.md#a-recreated-resource-reacquires-its-released-record-at-its-stable-generation)). The
`ChainSpec` case "a recreated cluster replaces its released record at its stable generation" passed.
The next run passed `10/10`: all five cases of both variants, including each variant's same-run restart. It ran
2026-12-13 21:46:56 to 2026-12-14 03:57:58 UTC as `poetry run hostbootstrap run --project-root demo test run all` in
the dedicated x86_64 Ubuntu 24.04 CPU guest (nested KVM, Incus, 10 CPU, 24 GiB, 220 GiB disk). The 57 GiB finding
above is the desktop's own `/`, which this run did not use.

2026-12-14, same guest: the bare `hostbootstrap test run cluster-live` passed 1/1 (run `run-6beb01422e13`,
[Sprint 16.120](phase-16-cluster-lifecycle-and-cordoning.md)), its workload ready, and `docker inspect` of its one
control-plane node reported 2 CPU, 2 GiB memory and 4 GiB memory plus swap. The demo's control-plane node, inspected
after a Production `project up`, reported 5 CPU, 9663676416 bytes of memory (9 GiB) and 19327352832 bytes of memory
plus swap. Docker and Kind reported no containers or clusters before or after `cluster-live`. The host static gate
passed on the desktop the same day, 04:00 to 06:12 UTC: `cabal test all` from `core/` (6077 of 6077) and from `demo/`
(349 of 349), `check_code`, and `test_all` (387 passed, coverage 100%).

#### Remaining Work

None.

### Sprint 24.84: The in-VM Docker daemon is a planned resource and the image build consumes its Ready [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

`buildProjectImage` runs in the metal frame inside `runVmBootstrap`, behind a non-authorizing `ObservedReady DockerDaemon`
that `waitDockerReady` mints after the guest Docker install. The demo plan declares no Docker resource, because the
`core:ensure-docker` operation key that `DockerResourceKind` names exists only for an `ensureStep "docker"` node, and the
install is a `guestStep` inside the bootstrap rather than a plan node. This sprint makes the in-VM daemon a planned
resource and the image build its consumer ([Sprint 24.70](#sprint-2470-the-demos-image-push-consumes-plan-indexed-registry-readiness-done)
supplied `withPlanProbe` and the registry half).

#### Deliverables

- The metal-frame segment declares an `ensureStep "docker"` node after the pristine bootstrap, whose action
  (`runVmDockerInstall`) is the guest Docker install and `waitDockerReady`, split out of `runVmBootstrap`; the project-image
  build (`runVmImageBuild`) moves to a `buildImageStep` node after it. `runVmBootstrap` now ends at the key install. Each node
  re-observes the VM and the host it needs, because a plan node holds nothing the previous node computed.
- The build node names the Docker resource from its own execution (`withNodeResourceOfKind` over `DockerResourceKind` and
  `core:ensure-docker`), mints a `DockerDaemonProbe` with `withPlanProbe`, and passes the `awaitPlanReady` result to
  `buildProjectImage`, which takes `Ready scope planId dockerId DockerResource DockerDaemonReady` and no `ObservedReady`.
- The Direct lane is recorded as the provider-less lane that declares no Docker resource: its image build is
  `runAuthenticatedDirectImageBuild`, which never consumed `buildProjectImage` or an `ObservedReady DockerDaemon`, and its host
  Docker is the project's tool, not a planned resource ([the rationale](rationale.md)).
- `DockerDaemon` is deleted.

#### Validation

Under `cabal test hostbootstrap-demo-test` from `demo/`: a `CommandsSpec` case that the plan carries the two nodes in
order with the Docker key, a scoped guard that `buildProjectImage` takes no `ObservedReady` argument, and the existing
plan-shape cases updated for the two added nodes. Then the demo host-static gate and the live `10/10` matrix on the next
acceptance run, which is the only observation of the split bootstrap.

2026-12-08: `runVmBootstrap` was split into `runVmBootstrap` (to the key install), `runVmDockerInstall` (the `ensureStep "docker"`
node), and `runVmImageBuild` (the `buildImageStep` node, whose body is `buildVmProjectImage`). `runVmImageBuild` names the Docker
resource of its own plan prefix with `withNodeResourceOfKind execution DockerResourceKind demoDockerResourceKey`
(`core:ensure-docker`), mints `Ready scope planId dockerId DockerResource DockerDaemonReady` through `withPlanProbe DockerDaemonProbe`
over the new `dockerDaemonProbe` and `awaitPlanReady dockerPoll`, and `buildProjectImage` takes that witness; `DockerDaemon` and the
`ObservedReady DockerDaemon` return of `waitDockerReady` are gone, and the registry probe's first-generation fold moved to a
shared function (since deleted). Under `cabal test hostbootstrap-demo-test` from `demo/`, 344 of 344 passed (`-Werror` build clean):
the new `CommandsSpec` case "the in-VM Docker daemon is a planned resource and the image build consumes its plan-indexed Ready"
(the chain declares bootstrap, `ensureStep "docker"`, `buildImageStep`, and copy-source in that order; the build names the Docker
key through `withNodeResourceOfKind`, `withPlanProbe DockerDaemonProbe`, and `awaitPlanReady`; `buildProjectImage`'s signature takes
the plan-indexed `Ready` and no `ObservedReady DockerDaemon` survives; on `linux-cpu` and `windows-cpu` the `core:ensure-docker`
key is a plan node preceding the `build-image` node), the updated "pristine guest setup uses the closed probe-first bootstrap before
post-bootstrap delivery" (the Docker install is asserted in `runVmDockerInstall` and absent from the bootstrap node), the updated
Direct/VM build-coordinator case (the VM call-site assertions now read `runVmImageBuild` and `buildVmProjectImage`), and
"VM and Direct operations partition by closed identity in exact order" (the VM plan has seven provider-role nodes, two more than
before). `fourmolu` and `hlint` are clean on the changed files. The split changes the plan the live handoff admits, which only a
provider VM can observe: the live `10/10` matrix was not run, so no live result is claimed (recorded in the phase's remaining work).

#### Remaining Work

None.

### Sprint 24.85: The registry Deployment has a prepared acquisition and a generation-checked readiness [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry/Deployment.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`, `core/hostbootstrap-core/src/HostBootstrap/Readiness.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`
**Production modules**: `HostBootstrap.Registry.Deployment`, `HostBootstrap.Reconcile`, `HostBootstrap.Readiness` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`

#### Objective

The registry half of the managed acquisition that § CC needs before a consumer can hold a registry probe to a managed
handle. The Deployment's own `metadata.generation` is the generation, read from the cluster, never the first-generation
constant. The demo's adoption is [Sprint 24.91](#sprint-2491-the-demos-registry-is-a-managed-record-with-a-release-and-re-acquisition-disposition-done)
and the Docker half is [Sprint 24.90](#sprint-2490-the-in-vm-docker-daemon-has-a-managed-acquisition-whose-generation-is-its-start-done)
([the rationale](rationale.md)).

#### Deliverables

- `withPreparedRegistryDeployment` prepares the acquisition under the node's own plan resource with one cluster edge, and
  `settleRegistryDeployment` yields a managed handle only for a rolled-out Deployment, at the generation the cluster reports.
- `registryServingReport` reports a later read against that handle, and `awaitManagedPlanReady` refuses a report whose
  generation the handle does not hold, for a consumer that owns no resource.

#### Validation

`cabal test hostbootstrap-core-test` from `core/` with `-p /registry/`: the `ReconcileSpec` cases
"a stale registry generation refuses the consumer's readiness" and "the registry Deployment status reads rollout and
absence" pass, with the rest of the selected `registry` cases. The refusal is at the consumer's readiness transition, which
applies the same version check the dependency snapshot applies at prepare time; no demo caller exists yet, and no live
cluster was used.

#### Remaining Work

None.

### Sprint 24.86: A service definition builds its backends from the decoded role [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Service.hs`,
`core/hostbootstrap-core/test/ActivationSpec.hs`, `core/hostbootstrap-core/test/SpecIndexSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrap.Service.Internal`, `HostBootstrap.Service` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: none
**Contracts checked**: `documents/architecture/composition_methodology.md`

#### Objective

`ServiceResourceBackend` and `ServiceBackend` are static values fixed in the service definition. The acquire callback sees only a
`RoleResourceRequest` name, role fields (the ports) are visible only to the handler, and the two backends cannot share the sockets
the acquire step binds, because neither can be built in `IO`. A project cannot therefore acquire the role's declared listeners.
The decision ([the rationale](rationale.md)) is a backend builder run once per decoded role: it receives the decoded `RoleParams`
and returns both backends from one `IO` action.

#### Deliverables

- `serviceProgramBuilderDefinition`, `serviceProgramDefinition`'s peer, takes the declared `RolePlanDraft` and a builder of type
  `forall specDigest configId secretDigest service. RoleParams specDigest configId secretDigest fields service -> IO
  (ServiceResourceBackend, ServiceBackend payload)`; `serviceProgramDefinition` is the builder that ignores its argument.
- `withDecodedServiceProgram` runs the builder once after decoding and refuses a builder that throws or that returns a backend
  whose own draft digest differs from the declared draft; `withSelectedServiceProgram`, which has no `IO`, never runs a builder
  and hands its callback the declared `RolePlanDraft` in place of the backends and the program, the decision recorded in its
  Haddock and in [the rationale](rationale.md). The demo's signing path reads only that draft.

#### Validation

Under `cabal test hostbootstrap-core-test` from `core/`: an `ActivationSpec` case that one builder's acquire and serve share a
value allocated in the builder, and that the acquire sees the decoded fields.

2026-12-08: `HostBootstrap.Service.Internal` gained `ServiceBackendBuilder` and `ServiceAction` now stores the declared
`RolePlanDraft` and the builder; `HostBootstrap.Service` gained `serviceProgramBuilderDefinition` and its `withDecodedServiceProgram`
runs the builder through `tryAny` and compares draft digests. Under `cabal test hostbootstrap-core-test --test-options='-p /service/'`
from `core/`, 69 of 69 passed, including the three new `ActivationSpec` cases in the group "service backend builder": "one builder's
acquire and serve share a value it allocated and acquire sees the decoded fields" (selection runs the builder zero times, decoding
once), "a built backend whose role plan draft differs from the declared draft is refused", and "a builder that throws refuses the
role instead of escaping". The pins this change named were updated: the two `SpecIndexSpec` export lists and the
`HostBootstrap.Service` row of `SealedExportInventory` (`-p /export/` 40 of 40). `-p /RoleLifecycleSpec/` passed 75 of 75 and
`-p /SchemaSpec/` 60 of 60; `-p /Coverage/` has only the known filter-induced failure of "every conditional family ran the branch its
row declares". `fourmolu` and `hlint` are clean on the changed files. Editing these covered paths expires the completion evidence of
two deferred phases, which `DocValidatorSpec` names (the test and context commands phase and the service runtime phase); their gate
re-runs are owed by those phases, not by this sprint.

#### Remaining Work

None.

### Sprint 24.87: The demo's web listeners are acquired sockets [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Web/Server.hs`,
`demo/hostbootstrap-demo.cabal`, `demo/test/WebServerSpec.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Web.Server` (2; cap 3)
**Sprint budget**: no new named contract; at most 300 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/operations/demo_runbook.md`

#### Objective

With [Sprint 24.86](#sprint-2486-a-service-definition-builds-its-backends-from-the-decoded-role-done), the demo sets
`type ListenApp DemoServicePayloads = AcceleratorHub -> Socket -> IO ()` (the hub is the state the two listeners share, which
the builder allocates and `backendServe` supplies, [the rationale](rationale.md)), its builder binds the web role's two declared listeners in
`serviceAcquireResource` from the decoded fields and keeps them in a value shared with `backendServe`, and the web application
serves on the given sockets and binds no port of its own.

#### Deliverables

- `serveWebWithConfig` and the new `serveAcceleratorIngress` serve on supplied sockets and name no port; `runLinkedListeners`
  runs any list of listener actions as one lifetime; `bindListenerSocket` is the one bind, used by the acquire step.
- The web role declares two listener resources (`public-listener`, `accelerator-ingress-listener`); `backendServe` hands each
  application the socket acquired under its resource name, and `serviceReleaseResource` closes it. `network` joins the demo's
  build-depends (it is already in the warm store as a dependency of `warp`).

#### Validation

A `WebServerSpec` case that binds an ephemeral socket, hands it to the web application, and gets `200` for `/` on that socket; and
a `CommandsSpec` case with a counting fake resource backend that `backendServe` runs each application once with the socket
acquired for its resource name. Then the live `10/10` matrix.

2026-12-08: `webRoleBackends` in `HostBootstrapDemo.Commands` is the web role's builder (`demoServicesFor` registers it through
`serviceProgramBuilderDefinition`); its acquire binds each declared listener from the decoded `WebServiceConfig`, probe and release
act on the held sockets, and `backendServe` runs the applications through `runLinkedListeners`. `HostBootstrapDemo.Web.Server`
gained `bindListenerSocket` and `serveAcceleratorIngress` and lost its port-naming `run` calls. Under `cabal test
hostbootstrap-demo-test` from `demo/`, 343 of 343 passed (`-Werror` build clean). New cases: `WebServerSpec` "the public application
serves on the socket it is handed and binds no port of its own" (a raw HTTP request answered `200 OK` on the handed ephemeral socket,
whose port is unchanged), "a listener socket binds the given port and refuses one that is occupied", and "a failed listener
terminates the linked service and stops the others" (replacing the old bind-failure case, whose subject moved to acquisition);
`CommandsSpec` "the web role binds its two declared listeners at acquire and serves each application once on its own socket" (both
ports accept connections after acquire and before serve, each application ran once with the socket of its own port, release closed
the listener) and "an occupied port refuses at acquire and an unacquired listener name is refused at serve". The plan asked for a counting fake
resource backend; the real builder is exercised on ephemeral ports instead, which observes the same property without a fake. `fourmolu` and `hlint` are clean on the changed files apart from hints already present in `CommandsSpec`. The
live `10/10` matrix was not run (no kind/docker matrix is possible in this session), so no live result is claimed; it is owned by
the live observation sprint recorded in the phase's remaining work.

#### Remaining Work

None.

### Sprint 24.88: The accelerator role calls its ingress and works its worker from its role fields [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Accelerator/Daemon.hs`,
`demo/test/CommandsSpec.hs`, `demo/test/WebServerSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Accelerator.Daemon` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/accelerator_daemon.md`

#### Objective

The accelerator application reads `HOSTBOOTSTRAP_ACCELERATOR_READY_FILE` and `HOSTBOOTSTRAP_ACCELERATOR_SHUTDOWN_FILE`, runs
`detect`, and is served through `serve`, although it binds no listener: it dials the web service's accelerator ingress and runs
its own worker process. This sprint expresses it as what it does, a `call` over an acquired ingress peer and a `work` over an
acquired worker, with its readiness file, shutdown file, and substrate in its decoded role fields. It depends on
[Sprint 24.86](#sprint-2486-a-service-definition-builds-its-backends-from-the-decoded-role-done) for the builder that
acquires the peer.

#### Deliverables

- `AcceleratorRoleFields` carries the readiness path, shutdown path, substrate and architecture, and the ingress endpoint; the role
  calls neither `lookupEnv` nor `detect`. The facts a configuration cannot hold reach the projection through an
  `AcceleratorLaunch` closed over by `demoServicesFor`; `demoServices` is `demoServicesFor Nothing`, whose accelerator projection
  refuses ([the rationale](rationale.md)). The in-cluster manifest and the host daemon launch no longer export the endpoint,
  readiness, or shutdown variables.
- The service definition, `declaredInClusterAcceleratorStep`, and `declaredHostAcceleratorStep` declare `network-connect` and
  `process`, and the role requests no `listener` resource: its two resources are `worker` and `ingress`, its program is one `work`
  warm-up over the worker and one `call` over the ingress peer, and `Daemon.hs` exports `acquireAcceleratorWorker` and
  `runAcceleratorIngress` in place of serveAcceleratorDaemonWithConfig.

#### Validation

A `CommandsSpec` case that decodes accelerator role fields carrying the readiness and shutdown paths, and that the service
definition and both activation declarations carry `network-connect` and `process` with no `network-listen` and no `listener`
request. Then the live `10/10` matrix.

2026-12-08: `AcceleratorRoleFields`, `AcceleratorLaunch`, `demoServicesFor`, `acceleratorRoleBackends`, the two plan declarations,
`prepareDemoServiceActivation`/`prepareDemoServiceActivationFor` (now taking `Maybe AcceleratorLaunch`), the in-cluster manifest (no
`HOSTBOOTSTRAP_ACCELERATOR_*` variables; `clusterAcceleratorReadyFile` serves both the role field and the pod's readiness probe),
and the host daemon launch changed together with Sprint 24.87. Under `cabal test hostbootstrap-demo-test` from `demo/`, 343 of 343
passed with the `-Werror` build clean. New and updated `CommandsSpec` cases: "the accelerator role's fields carry its readiness path,
shutdown path, substrate, and ingress, and it reads no ambient state" (the rendered wire carries the launch's paths, `linux-cpu`,
`amd64`, and the endpoint; a registry with no launch refuses; the accelerator source names no `lookupEnv`, `getEnv`, `detect`,
`NetworkListenName`, `bindListenerSocket`, or `"listener"` and does name `NetworkConnectName`, `call`, and `work`), "each role
declares its own effect row, not the union of both" (accelerator `[NetworkConnect, ProcessSpawn]`, no `NetworkListen`), both
activation-declaration cases (`network-connect`, `process`), the finalized-projection activation case, and the manifest case (no
endpoint or readiness variable in the pod). The role wire gained fields, so the signed specification digest changed: the golden in
"the build binding carries the pinned runtime specification digest on both routes" moved from `b15dfb85d20e43c7` to
`9cbf93d03abf879c`, a deliberate edit as that case requires. Not exercised here: `acquireAcceleratorWorker`, the warm-up `work`, and
the ingress `call` need a built worker and a live web ingress, so they are observed only by the live `10/10` matrix, which was not
run and for which no result is claimed (recorded in the phase's remaining work).

#### Remaining Work

None.

### Sprint 24.89: The provider wall reservation binds the wall and not a workload partition [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Ensure/Colima.hs`, `core/hostbootstrap-core/test/BudgetSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Budget`, `HostBootstrap.Cluster.Budget.Internal`,
`HostBootstrap.Ensure.Colima` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines. The WSL provider start this sprint first
named is [Sprint 24.93](#sprint-2493-a-wsl-provider-start-settles-the-global-wall-through-the-provider-wall-reservation-done).
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/resource_budgeting.md`, `documents/architecture/unrepresentable_state.md`

#### Objective

The reservation took a `BudgetPartition` that no call read and that a provider node cannot construct
([the rationale](rationale.md)).

#### Deliverables

- `ProviderWallReservation` and the prepared calls and permits built on it carry no workload-set or partition index.
- `withStepProviderWallReservation` mints the reservation from a step execution's plan digest and `PreparedGate`, only for
  the executing node's own provider resource.

#### Validation

`cabal test hostbootstrap-core-test` from `core/` with the `BudgetSpec`, `ColimaSpec` and `SchemaSpec` groups: 445 of 445
passed, including "a step reserves the provider wall only from the provider's own node". The `CompileFailSpec` fixtures for
the forged, caller-fenced and role-coerced reservation still reject. The CrossPartitionProviderWallReservation fixture is
removed with the index it pinned. No live wall was touched.

#### Remaining Work

None.

### Sprint 24.90: The in-VM Docker daemon has a managed acquisition whose generation is its start [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/test/ResourceRecordSpec.hs`
**Production modules**: none beyond those of Sprints 24.95 and 24.96 (0; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

The Docker half of the work that [Sprint 24.85](#sprint-2485-the-registry-deployment-has-a-prepared-acquisition-and-a-generation-checked-readiness-done)
did for the registry: the daemon has a managed acquisition whose generation comes from its start time, and a settled
answer for what its record does on a reverse.

#### Deliverables

- A core acquisition and probe report for the daemon with a stale-start refusal, delivered by
  [Sprint 24.95](#sprint-2495-the-docker-daemons-generation-is-its-start-instant-done), and the restart successor by
  [Sprint 24.96](#sprint-2496-a-repeated-up-and-a-restarted-daemon-settle-their-own-managed-records-done).
- The record has no release: a preserved step's own resource is no member of a recovered record set, so no recovery
  dispatcher, migration admission or reverse forest meets it ([the rationale](rationale.md)).

#### Validation

`cabal build hostbootstrap-core-test` from `core/` under `-Werror`. `core/hostbootstrap-core/test/ResourceRecordSpec.hs`:
"a preserved step's resource is no member of a recovered record set"; the whole spec passed 28 of 28 on `linux-cpu`.
No live daemon or virtual machine was used.

#### Remaining Work

None. The demo's `ensure-docker` and image-build adoption is
[Sprint 24.101](#sprint-24101-the-demos-docker-install-and-image-build-use-the-managed-daemon-done).

### Sprint 24.91: The demo's registry is a managed record with a release and re-acquisition disposition [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`
**Production modules**: those of Sprints 24.94, 24.96, 24.98, 24.99 and 24.100 (this sprint adds none)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

`deploy-registry` acquires through the prepared registry acquisition and `push-image` reads the carried handle through
`awaitManagedPlanReady`. A carried handle is only reachable through a persisted resource settlement, so the record needs
a released successor when the cluster is destroyed and a re-acquisition that accepts its own prior record.

#### Deliverables

- Registry generations that order across recreation
  ([Sprint 24.94](#sprint-2494-a-registry-generation-orders-across-recreation-done)) and the prior-record proof for a
  repeated `project up`
  ([Sprint 24.96](#sprint-2496-a-repeated-up-and-a-restarted-daemon-settle-their-own-managed-records-done)); a
  respecified Deployment under an owned record still refuses.
- The reader and the release
  ([Sprint 24.97](#sprint-2497-the-recovery-snapshot-yields-an-operations-declared-cluster-object-done),
  [Sprint 24.98](#sprint-2498-the-reverse-batch-removes-a-hosted-registry-before-recording-its-release-done)), and the
  release carried by the cluster's own
  ([Sprint 24.100](#sprint-24100-a-cluster-release-carries-the-records-of-what-the-cluster-hosted-done)).
- The demo's VM chains use the managed acquisition and the push consumes the managed readiness.

#### Validation

`demo/test/CommandsSpec.hs`: "the image push consumes a plan-indexed registry Ready minted for the plan's registry
resource", under `cabal test hostbootstrap-demo-test` from `demo/`, 344 of 344 passed.
`core/hostbootstrap-core/test/ReconcileSpec.hs` passed 102 of 102 with the release, repeated-acquisition and refusal
cases. No live cluster, registry or provider was used.

#### Remaining Work

None. [Sprint 24.99](#sprint-2499-the-demo-adopts-the-managed-registry-record-done) records the
live registry acquisition, migration, and release. The full matrix is part of the phase gate.

### Sprint 24.92: The Harness codec refuses another run's config [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Authority/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Vocab.hs`,
`demo/src/HostBootstrapDemo/Config.hs`, `core/hostbootstrap-core/test/SchemaSpec.hs`, `demo/test/ConfigSpec.hs`
**Production modules**: `HostBootstrap.Config.Authority.Internal`, `HostBootstrap.Config.Vocab`,
`HostBootstrapDemo.Config` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/generic_project_model.md`

#### Objective

Close the run-name equality that [Sprint 24.4](#sprint-244-plan-owned-profileroot-and-service-target-projection-done) could
only hold at assembly ([the rationale](rationale.md)).

#### Deliverables

- `harnessConfigAuthorityNamesRun` answers whether a candidate is the authority's run; no getter is exported.
- The demo's Harness codec admits only a `HarnessRun` its authority names.

#### Validation

Core: the `SchemaSpec` case "a harness config authority names only its own run", with "harness plaintext has no parallel
config-run getter" still passing. Demo: the `ConfigSpec` case "each profile codec refuses the other scope's profile", which
also refuses another run's name, under `cabal test hostbootstrap-demo-test` from `demo/`.

#### Remaining Work

None.

### Sprint 24.93a: Reobserve and fence the WSL wall epoch across invocations [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Wsl2/GlobalWall/Host.hs`,
`core/hostbootstrap-core/test/WslGlobalWallHostSpec.hs`
**Production modules**: `HostBootstrap.Wsl2.GlobalWall.Host` (1; cap 3)
**Sprint budget**: one durable wall epoch contract; at most 100 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/wsl2.md`

#### Objective

Give the prepared provider adapter a read of the wall's own durable epoch and a conditional restore that
checks the same epoch inside the wall's exclusive entry. Preserve the current user's wall APIs and
report whether an apply found that the exact wall was already in place.

#### Deliverables

- The same durable receipt checks owner, managed spec, reservation and receipt before returning an epoch.
- A release that observed an older wall cannot restore a newer acquisition of the same request.
- A repeated apply observes the managed file and distinguishes existing exact bytes from a new acquisition.

#### Validation

On 2026-12-19, `cabal test --offline hostbootstrap-core-test --test-show-details=direct` from `core/`,
selected to `WslGlobalWallHostSpec`, passed all 70 cases in 12.32 seconds on x86_64 Ubuntu 24.04.5
with GHC 9.12.4 and Cabal 3.16.1.0. The final selection also included the sealed export inventory and
passed all 71 cases in 12.87 seconds. The real temporary wall retained the same bytes and active epoch
on a foreign-owner, incompatible-spec, or stale-epoch observation. The successor epoch could restore
the original absence. The second apply preserved the epoch and reported the wall already exact.

Fourmolu passed for the driver and its wall spec, HLint passed for the production module, and the
standalone documentation gate passed. All 23 Done deferred-phase digests still match.

#### Remaining Work

None.

### Sprint 24.93b: Validate and settle the exact prepared WSL wall call [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Budget/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Wsl2/GlobalWall/Windows.hs`,
`core/hostbootstrap-core/test/BudgetSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/WslGlobalWallHostSpec.hs`, `core/hostbootstrap-core/test/WslGlobalWallWindowsSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Budget`, `HostBootstrap.Cluster.Budget.Internal`,
`HostBootstrap.Wsl2.GlobalWall.Windows` (3; cap 3)
**Sprint budget**: one prepared wall settlement contract; at most 200 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/wsl2.md`, `documents/engineering/resource_budgeting.md`

#### Objective

Check the complete reservation lineage and immutable WSL budget before entering the wall. Convert the
native wall observation to a settlement permit, carrying the wall epoch and journal fence independently.

#### Deliverables

- The backend settlement path compares every reservation coordinate to the same prepared gate and
  compares the entire resource budget, including storage even when the managed file bytes are identical.
- The applied observation yields the opaque WSL lease and its exact wall epoch through the existing settlement.
- A portable case proves the complete preparation, refusal, acquisition and observation over a real temporary
  wall location. Sprint 24.93 places the boundary inside the provider's native transaction.

#### Validation

On 2026-12-19 the focused core selection passed 19 cases in 12.19 seconds on native x86_64 Ubuntu 24.04.5
with GHC 9.12.4 and Cabal 3.16.1.0. It included the prepared WSL wall, the Windows platform-boundary
cases, the private provider-wall settlement controls and the sealed export inventory. The prepared case
used a real temporary file and protected store. Changing the gate's plan or provider operation, or changing
only the budget's storage ceiling, left the callback uninvoked and the file byte-identical. The exact call
used journal fence 27 and observed the distinct native wall epoch. Its repeat was unchanged, and the
epoch-checked restore reproduced the original bytes.

The same case detected the compiled adverse candidate in 0.51 seconds. In an isolated copy, the checked
source `c6f51698fccd65478046d531b7d5b7722b0b723a8b27ae5224a3e5f2e006badb` was changed to
`ff4fcf6c112ca6b921aee58b027b75f2690f95d5dac87859aefce241769d11e6` by omitting the complete budget
comparison and keeping the rendered body comparison. The case failed on the expected pre-effect refusal:
the candidate admitted the wrong storage ceiling whose rendered wall bytes were identical. The isolated
source was restored and its bytes matched the working candidate. A second compiled candidate
`981e6bfc5af87f24506145a6e06cac77925957a434e4b92e2c51c43f40017db4` removed the pre-effect gate check
and kept the settlement check. The case failed in 0.40 seconds because the callback had run before that
later refusal. After restoring the exact source, the same case passed in 0.43 seconds in the isolated copy.

After the import guard repair, the same case passed in 0.75 seconds on source
`701f5a43f06cefb8f353da23b656b3ee89e4d20a6ad123d490eeb9c90c0a3a3b`. Both controls detected their
intended change again: the incomplete budget check `1eb63f556f2e9cd8514993dd20e0f1e957900814f4c284bdd1aaaa7aa6726203`
accepted the storage mismatch in 0.72 seconds, and the late gate check
`4eb4e77ca296631335a5ad8300e6d32bffd940fd53e0b078c37d4d3a3c0737cb` called the writer despite refusing
settlement in 0.67 seconds. The restored source passed the exact case in 0.67 seconds.

The repaired candidate passed the complete core suite, 6,333 of 6,333 cases in 4,077.66 seconds, in the
cluster lifecycle phase gate. That gate also passed its isolated control and its live cluster case.

#### Remaining Work

None.

### Sprint 24.93: A WSL provider start settles the global wall through the provider wall reservation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Wsl2/GlobalWall/Windows.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`
**Production modules**: `HostBootstrap.Command.LifecycleEntry`, `HostBootstrap.Wsl2.GlobalWall.Windows` (2; cap 3)
**Sprint budget**: one retained provider adoption and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/wsl2.md`

#### Objective

The root reverse driver resolves WSL2 from the admitted provider node and reads the provider generation
from its exact protected resource record. A separately prepared reachability call reapplies the wall
before a Destroy descends. Stop and delete consume their prepared local call and restore the wall.

#### Deliverables

- Both root modes use the same provider route and the same retained backend operations. The old demo
  callback has no WSL mutation path.
- Reachability and resource release retain distinct journal operations.
- The wall's settled epoch comes from the wall store. The journal gate authorizes the reach or release.

#### Validation

The portable `WslGlobalWallWindowsSpec.hs` cases in Sprint 24.93b settled the exact reservation over a temporary
wall location and left the bytes unchanged on mismatches. `TeardownSpec.hs` checks “prepared root reachability
journals its own operation before child descent” and verifies the selected provider generation comes from the
protected store. `ProviderBackendSpec.hs` checks “retained WSL reverse refuses another plan or operation before
touching provider state”. The Windows and WSL2 acceptance phase owns the native wall checks.

On 2026-12-20 on native x86_64 Ubuntu 24.04.5, the exact-case selection in the unfiltered gate's
built core test executable passed five cases in 4.09 seconds. It verified the prepared root reachability
and retained WSL reverse assertions above, exact protected generation selection, WSL budget refusal,
and the prepared wall's real temporary file. The unfiltered recursive-lifecycle gate is tracked in that
phase's qualification sprint.

#### Remaining Work

None.

### Sprint 24.94: A registry generation orders across recreation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Registry/Deployment.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`
**Production modules**: `HostBootstrap.Registry.Deployment` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`

#### Objective

A stable resource record admits a successor of a released member only at a strictly newer generation. The registry's
generation was `metadata.generation`, which restarts at 1 for a recreated Deployment, so a registry applied after a
release could never settle ([the rationale](rationale.md)).

#### Deliverables

- The generation read from the live Deployment orders by creation instant and then by `metadata.generation`.
- An unreadable timestamp, or a specification revision outside its room, is refused.

#### Validation

`cabal test hostbootstrap-core-test` from `core/` with the `ReconcileSpec` group, including "a recreated registry
Deployment orders after the released one", "the registry Deployment status reads rollout and absence" and "a stale
registry generation refuses the consumer's readiness". No live cluster was observed.

#### Remaining Work

None.

### Sprint 24.95: The Docker daemon's generation is its start instant [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/DockerDaemon.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`, `core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrap.DockerDaemon`, `HostBootstrap.Reconcile` (2; cap 3)
**Sprint budget**: one new named contract, the daemon acquisition; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`

#### Objective

The core half of the daemon's managed acquisition ([the rationale](rationale.md)). The record's persistence across
restarts and its record's disposition are in [Sprint 24.90](#sprint-2490-the-in-vm-docker-daemon-has-a-managed-acquisition-whose-generation-is-its-start-done).

#### Deliverables

- `withPreparedDockerDaemon` prepares the acquisition from the owning node only.
- A daemon observation, settlement, and probe report whose generation is the service's start instant; an inactive
  daemon settles nothing.

#### Validation

`cabal test hostbootstrap-core-test` from `core/` with the `ReconcileSpec` group, including "a restarted Docker daemon
is refused against the managed start generation", and the `AuthoritySpec` sealed-export inventory. No live daemon was
observed.

#### Remaining Work

None.

### Sprint 24.96: A repeated up and a restarted daemon settle their own managed records [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Chain.hs`, `core/hostbootstrap-core/src/HostBootstrap/DockerDaemon.hs`,
`core/hostbootstrap-core/test/ChainSpec.hs`
**Production modules**: `HostBootstrap.Reconcile`, `HostBootstrap.Lifecycle.ResourceRecord`, `HostBootstrap.Chain`
(3; cap 3; `HostBootstrap.DockerDaemon` only re-exports the adapter name)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`

#### Objective

The registry and daemon acquisitions stamped their record with the invocation's journal version, so a second
`project up` against an unchanged resource would render different bytes and refuse its own record. A restarted daemon
had no admitted successor at all ([the rationale](rationale.md)).

#### Deliverables

- The registry and daemon acquisitions carry the first record version, so an unchanged resource renders the record
  already held.
- `verifyReacquiredResourceSuccessorKernel`, used by both settlement writers, adds one successor to the released one:
  the daemon's own owned record, under `dockerDaemonResourceAdapter`, at a strictly newer start.
- An older start, or a newer start under another adapter, still refuses.
- The sealed-export pin names `dockerDaemonResourceAdapter`.

#### Validation

Focused `cabal test hostbootstrap-core-test` runs from `core/`. The `ChainSpec` cases "a project up after destroy keeps
the daemon record and a restarted daemon replaces it", which drives `project up` and `project destroy` through the real
interpreter, and "an owned record is not replaced for a newer start under another adapter" pass. The `ChainSpec`,
`ReconcileSpec`, `ResourceRecordSpec`, `RegistrySpec` and sealed-export groups ran 392 cases with one failure, the
export pin for `HostBootstrap.DockerDaemon`, which passes after its update. The `/ResourceRecord/` selection, with its
compile-fail refusals, passed 33 of 33. `cabal test hostbootstrap-demo-test` from `demo/` passed 344 of 344. No live
daemon, registry or cluster was observed, and no demo node calls either acquisition yet.

#### Remaining Work

None. The releases and the demo adoption stay in
[Sprint 24.90](#sprint-2490-the-in-vm-docker-daemon-has-a-managed-acquisition-whose-generation-is-its-start-done) and
[Sprint 24.91](#sprint-2491-the-demos-registry-is-a-managed-record-with-a-release-and-re-acquisition-disposition-done).

### Sprint 24.97: The recovery snapshot yields an operation's declared cluster object [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Plan` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: none

#### Objective

A recovered teardown holds only the plan snapshot, which retained the declared cluster object but could not read it back
([the rationale](rationale.md)).

#### Deliverables

- `canonicalPlanRecoveryClusterObjectKernel` returns the one cluster object of the step that owns a frame's operation, and
  refuses another frame or an operation that retained none.
- The strict canonical grammar of the field is unchanged; the same parser now returns the values it checked.

#### Validation

Focused runs of the built `hostbootstrap-core-test` from `core/hostbootstrap-core/`. The `ProjectPlanSpec` case
"cluster object probe descriptions bind the exact admitted object store" reads the object back from the admitted
snapshot bytes and refuses another frame and an operation that retained none; with the `/registry/` and
`/sealed export/` selections it ran 47 tests, all passing.

#### Remaining Work

None.

### Sprint 24.98: The reverse batch removes a hosted registry before recording its release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`, `core/hostbootstrap-core/test/ClusterBackendSpec.hs`,
`core/hostbootstrap-core/test/FakeCluster.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Command.Child.Reverse`,
`HostBootstrap.Command.Child` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

An owned registry record had no release in either child reverse path ([the rationale](rationale.md)).

#### Deliverables

- `releaseHostedRegistryDeployment` deletes the retained Deployment under the cluster lock, and answers success only when
  the delete succeeds or the cluster has no node. A foreign gate, a record that is not owned and a superseded cleanup
  generation refuse before any effect.
- The recovered child batch installs it for `project:deploy-registry` under the `project-managed` adapter.
- The live child reverse runs it when the node's prepared predecessor is an owned record. An unproven removal keeps the
  record and reports the node retained, so the reverse does not newly fail.
- `documents/architecture/lifecycle_state_model.md` states the release rule.

#### Validation

`cabal build hostbootstrap-core-test` from `core/` under `-Werror`. Runs of the built test binary: the
`ClusterBackendSpec`, `RecoverySpec` and reverse-child selection passed 148 of 148, including
"a hosted registry is released only when its Deployment or its cluster is gone", which drives the release against
fake `kubectl` and `docker` executables, and "the reverse lifecycle child is storeless and exact", whose one source
pin follows the new predecessor argument. `cabal test hostbootstrap-demo-test` from `demo/` passed 344 of 344. No live cluster, registry or provider was used.

#### Remaining Work

None. [Sprint 24.99](#sprint-2499-the-demo-adopts-the-managed-registry-record-done) records the
live release over the retained registry bundle.

### Sprint 24.99: The demo adopts the managed registry record [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`demo/test/CommandsSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/Spec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrap.Cluster.Backend` and the one-line migration
admission in `HostBootstrap.Lifecycle.Mode` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

`deploy-registry` acquires a managed registry record and `push-image` reads the carried handle through
`awaitManagedPlanReady`, without `project destroy` newly refusing ([the rationale](rationale.md)).
The [NVIDIA acceptance phase](phase-27-nvidia-gpu-substrate.md) observes the Direct chain's registry
on its native substrate. The worked demo qualifies the VM chain on `linux-cpu`.

#### Deliverables

- The recovered batch releases a registry record whose Deployment cannot be reached after it has released the cluster:
  record-key order already puts `core:deploy-kind` first, so the existing proof of removal holds.
- The VM chains' registry node declares its effect preflight and acquires through
  `withPreparedReadyRegistryDeployment`, which takes the cluster handle and probe from the node's own cluster readiness;
  the push holds its probe to the carried handle. The Direct chain's registry is recorded by
  [Sprint 24.103](#sprint-24103-the-direct-chains-registry-is-a-managed-record-done).
- A Production migration admits the registry's `project-managed` member in a child frame, whose batch holds the adapter.
- A fake-tool test runs forward, destroy and forward again over one store through the live child reverse, and drives the
  recovered batch's dispatch with a registry record. A second forward on the recovered path would need every fixture node
  above the registry to re-acquire, and adds no check the live path does not make.

#### Validation

`demo/test/CommandsSpec.hs`: "the image push consumes a plan-indexed registry Ready minted for the plan's registry
resource" also asserts the acquisition; the demo suite passed 344 of 344 under `-Werror` on `linux-cpu`.
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`: "a hosted registry is released only when its Deployment or its
cluster is gone" also asserts the member order; the spec passed 115 of 115.

`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, over real child processes and fake `kubectl`, `docker`, `kind`
and provider tools: "a routed hosted registry record is acquired, released, and acquired again over one store" runs up,
destroy, up, destroy through the live child reverse, and the second up needs
[Sprint 24.102](#sprint-24102-a-nodes-own-released-record-is-no-grant-prerequisite-done). Its forward nodes settle the
cluster and registry records through the production acquisitions with a fixture cluster probe; no cluster is created.
"an abandoned run's recovered batch releases its hosted registry record" runs one abandoned forward and its recovered
batch over a seeded registry record; it does not run a second forward on that path. No live cluster, registry or
provider was used.

2026-12-16, live, on the Incus lane (Sprint 24.46 records the sequence over the same tree and guest): the first
`project up` acquired the registry in the VM chain and its `push-image` step pushed the image to the registry address
the cluster step published, a second `project up` ran no step, `project down` and the later `project destroy` each left
the registry record `released`, and the `project up` after `destroy` exited 0 with the record `owned` again before the
closing `project destroy` released it. That is the first `project up` after a `destroy` in these records that reached an
exit status.

2026-12-18, native x86_64 Ubuntu 24.04.5. Three focused core registry cases passed in 17.41 seconds,
including the routed acquisition and reuse and the recovered batch with fixture tools. A separate
temporary test of the actual release adapter on the dedicated Linux CPU guest passed in 50.88 seconds
using real Kind, Docker, and kubectl. The retained plan named a provider-side state directory different
from the executing frame's directory. An existing provider-side directory without a kubeconfig yielded
a refusal, and kubectl still listed the Deployment. With the provider-side directory absent, the adapter
used the executing frame's state and removed the Deployment. Kubectl then confirmed the Deployment was
absent while the same cluster still answered `/readyz`. The fixture released its cluster and the guest
had no remaining Kind cluster, container, or nested instance. This run exercised the path selection and
deletion with real tools through the core adapter. The Production migration is still owed.

On the same guest, `poetry run hostbootstrap run --project-root demo project init` exited 0 after the
cold demo build. The ensuing `project up` ran from 17:03:07 to 19:17:39 UTC and exited 0. It
provisioned the owned Incus VM, compiled the binary there, and built the derived image from published
CPU/amd64 base `sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08`.
The registry accepted project manifest `sha256:44edc6d6c8330f84e88b6688b24a7bc72c5dbf9aab4ec9d19fdce2e54430ff27`.
The web endpoint answered and the in-cluster accelerator daemon reached Ready.

On matt-caledon-desktop, `cabal build all` and `cabal test hostbootstrap-demo-test` from `demo/` exited 0.
The demo suite passed all 406 cases in 52.25 seconds under GHC 9.12.4. The native demo test included
the registry acquisition and carried readiness assertions.
The native demo executable's `check-code` then exited 0 with the configured source root set to the
demo directory. Source inventory, fourmolu 0.19.0.1, hlint 3.10, readability over 28 inputs, and the
warning-clean build with tests and benchmarks enabled all completed.

`cabal test all` from `core/` exited 0 on the native host with the inherited open-file soft limit of
524,288. The test binary built before the new registry migration case ran 6,324 cases in 4,908.36
seconds. The aggregate also passed the core-prefix and source-inventory controls. The opt-in live
provider component reported that its confirmation was absent.
`cabal test all` from `demo/` reported Pass for the demo and core suites, the provider component,
and both quality controls. `poetry run python -m hostbootstrap.check_code` passed Ruff, Black,
and mypy, and `poetry run python -m hostbootstrap.test_all -q` passed all 463 cases.

An isolated process-transport fixture refused migration with `resource record set membership differs
from the snapshot` when its plan included reverse steps that produced no resource record. Restricting
that fixture's membership to its recorded cluster and registry allowed the migrated Up to exit 0 and
the registry record to remain owned. The subsequent fixture Destroy refused its custom cluster reverse
adapter. Separately, the real Incus Production snapshot lists 13 members, including `core:build-pb`,
`core:build-image`, and `core:context-init`. The finished deployment held separate records for the VM,
source share, guest alias, cluster, and registry, plus the preserved Docker daemon record.

At 19:17:55 UTC the same public `project up` loaded a configuration whose only edit was the demo
message, changing its SHA-256 from `291b7f924fea29e3efb626e22bc4bc38c202414804b8fa69ecf1bd88ff29b62c`
to `8f64014dfa4e51340925903e9b7e8127a5f5ee1121a47c555f74025385608626`. It exited 1 at 19:18:01 UTC
with `resource record set membership differs from the snapshot`. The registry remained `owned` with
generation `1884941871742977` and resource version `1`. Kubernetes reported the same deployment UID
`efc27c8c-13f9-407c-9fc8-325afa7a92a9` and one ready replica before and after the refused migration.
After restoring the original config byte for byte, `project destroy` exited 0 in 26 seconds and left
the registry, cluster, guest alias, share, and provider records released. The dedicated guest had no
nested instance, no Docker container and no Kind cluster after cleanup. The reusable snapshot
membership work belongs to the [recovery and migration phase](phase-18-recovery-and-migration.md).

In a disposable copy on the same guest, the Linux CPU plan used explicit membership for work
contained by the provider or cluster. The focused `CommandsSpec` case passed with exactly five
members: `core:deploy-vm`, `core:copy-source`, the projected guest alias, `core:deploy-kind`, and
`project:deploy-registry`. The normal VM, alias and share reverse callbacks remained in the plan.
The Incus Production plan declares native reverse for the provider and its share and alias.
Sprint 18.35's simulated Incus fixture checked that Down retains those dependent records and
Destroy releases them after the provider settles. The live migration and reverse remain due here.

The registered case "Production migration retains and releases its hosted registry record" in
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs` passed on the Linux CPU guest. It seeds a
complete retained set for the provider, cluster, and registry, changes the Production configuration
through the same public Up entry, checks the registry record survives the migration, and proves Destroy
releases it. The selected assertion and the existing 49-case process-transport inventory check both
passed in 7.28 seconds. The provider, Kind, Docker, and kubectl in this process fixture are simulated.

On 2026-12-19 UTC the current candidate's `project destroy` accepted the retained version-11
plan and exited 0. An unchanged `project up` at 02:35 UTC exited 1 in snapshot persistence.
Revision 1 proposed digest `9cbf93d03abf879c:6e741c45e6bdec07d54d9a704f9ae3b96a091bfc1088482e243b336c2ed19a4b`
against retained `9cbf93d03abf879c:7016aae6608418dba917880b059b80fb3df6e2e84295c05532e8fe7baa8cd7f4`.
The configuration digest was unchanged and the nested Incus inventory was empty. The protected
lease was unbound after the refusal and the version-11 snapshot remained available for a retry.
[Sprint 18.36](phase-18-recovery-and-migration.md#sprint-1836-re-arm-the-installed-production-encoding-after-teardown-done)
owns the reusable re-arm path.

At 04:18:51 UTC on 2026-12-19 the public Production sequence began with `project init` in a
separate empty project root on the dedicated CPU guest. The 1,592 source files matched the working
checkout before Poetry installation and generated state. The source aggregate SHA-256 was
`129bf5d6f2098a9d963c7944c615c59992d348d53c7cea9bc608318847dc5187`. The guest had 10 CPUs, 23 GiB
of RAM, nested KVM, no visible NVIDIA device or driver, and an empty nested Incus inventory. It used
Docker 29.1.3, Kind 0.32.0, kubectl 1.36.1, and Helm 4.3.1. The earlier version-11 authority store
remains in its own test checkout.

`project init` exited 0 and generated config SHA-256
`b10ccbafab125d1714993c58727ca0b88124c419064b29b86c6a69274c8d38a8`. The first `project up` began
at 05:03:49 UTC. Its protected snapshot
`9cbf93d03abf879c:ed011171200b44187b256fe127dca3cfd363daffac7c8bf8f927b5c939b68365` uses version 13
and lists exactly the provider, source share, projected guest alias, Kind cluster, and registry.
The first protected resource observation found the Incus provider `owned` at generation 1 and
resource version 2.

The first Up pulled the published CPU amd64 base at
`sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08`. By 06:04 UTC it exited 1
when `build-image` required Git metadata for the working-tree source inventory. The provider and
preserved Docker daemon records remained owned and the nested VM was still running. The disposable
checkout now carries the source checkout's index and object metadata, with matching HEAD
`c29552553b41554f205432ebc325df248683426d` and matching tracked and untracked file rosters. The
unchanged-config public Up retry started at 06:05:05 UTC against the retained authority store.
It refused the consumed forward invocation. The runbook's failed-Up reverse continuation applies;
the same generated config remains in place for the public `project destroy`.

`project destroy` started at 06:05:47 UTC and exited 1. The retained VM was reachable, but the next
reverse descent attempted to launch `hostbootstrap-demo:local` before that project image had ever
been built. Docker's pull fallback for the missing local image failed. The reverse handoff ended
with a truncated child message and reported unsettled work through `core:deploy-vm`. This trial
reproduced the missing-image reverse failure recorded in [Sprint 24.46](#sprint-2446-the-consumers-provider-opens-on-every-lane-it-stops-done).

At 06:10:18 UTC the operator cleanup completed on the dedicated CPU guest. The sole VM matched
the claim and stable UUID in its protected Incus provider record, had only its generated root disk,
and had no Docker containers. After a stop and second claim and UUID check, the exact disposable
instance was deleted. The Incus inventory was empty. The two original stores were retained in
`/home/matt/hostbootstrap-phase24-20261219-registry-failed-up`. This reset is test setup. The successful
run still owes the public reverse evidence. The retry sequence began by running the image builder's
same source inventory against the repaired checkout before creating a provider.

The source inventory passed over 13 executable and 27 test inputs and emitted manifest SHA-256
`55a631aaef2ef7ba40275cf083d35c4f76260ec0a1433be85e68b54225249c7e`. `project init --force` exited 0
and reproduced the earlier config digest. The new `project up` began at 06:11:45 UTC on the
empty authority and provider stores.

The native demo preflight passed fourmolu on `app`, `src`, and `test`, HLint on `app` and `src`, and
the demo readability check over 28 inputs. The image still runs its own `check-code` route.

At 07:15 UTC the fresh VM had pulled the same published CPU amd64 digest, and BuildKit was running
the demo's in-image `check-code`. The running HLint process was visible in the nested VM. This run
passed source inventory and reached image construction, the stage the previous trial had refused.

By 07:57 UTC BuildKit run `oe8htbnt7iptg2ebrrsoyn7lq` had completed in 42 minutes 9 seconds. Its
in-image `check-code` step passed source verification, fourmolu, HLint, readability over 28 inputs,
and the warning-clean Cabal build in 2,409.8 seconds. The nested Docker engine listed
`hostbootstrap-demo:local` at `sha256:e0562343fd4cf5f55f1766f2e62ce620f1c04cc60a4a3eddc9ace60150fd38be`.
The provider, source share, and projected alias records were all `owned` at generation 1, and the
project container was running.

At 08:01 UTC the Kind cluster and registry records were `owned`. The registry's child plan digest
was `9cbf93d03abf879c:4197a241bd70730299021302540b2ef21963a4630381b8fbd54193afdb938834` and its
payload SHA-256 was `805012527d0282999bf56e9b9d01d802d7cdccd0b5e414a1be5033bffb68ff8a`, at
generation `1884990639964161` and resource version `1`. Kubernetes reported Deployment UID
`bb6ea3af-83c7-4108-bfd3-9d0628771342` with one ready replica. These are the predecessor observations
for the config-changing Up.

Production Up exited 0 at 08:09:15 UTC after 1 hour 57 minutes 30 seconds. The private registry
reported the pushed digest `sha256:e0562343fd4cf5f55f1766f2e62ce620f1c04cc60a4a3eddc9ace60150fd38be`.
The command reported a reachable web service and a successful in-cluster accelerator daemon rollout.
The protected resources and ready registry Deployment matched the earlier observations after Up exited.

At 08:09:37 UTC the next Up changed only the demo message, taking the config from SHA-256
`b10ccbafab125d1714993c58727ca0b88124c419064b29b86c6a69274c8d38a8` to
`e2f993f3b5ef6157672315d7e643bd665238c630397e8ee98340e1d0b1fd0ad0`. Up exited 1 on the capacity
guard: 12 GiB of available memory in the dedicated guest was below the 10 GiB budget plus 4 GiB
reserve. The protected migration record said `completed` and the lease said `migrated`. The six
resource records were byte-identical to the predecessor observations, and the registry Deployment UID
and ready replica count were unchanged. The workstation had about 31 GiB available before raising
the dedicated outer guest's memory allocation from 24 to 32 GiB.

The dedicated guest restarted with the new allocation at 08:12:20 UTC. Its first Incus daemon
startup stopped during `waitready`; restarting that service restored the nested VM. At 08:17:03 UTC
the same Kind container and registry Deployment were ready again. The exact registry payload, UID,
and ready replica count still matched the predecessor. The guest then measured 29,484,160 KiB
available. The same-candidate Up at 08:17:33 UTC exited 1 because its forward invocation had already
been consumed. The public reverse runs against that retained migrated revision.

The public Down at 08:18:08 UTC exited 1 at `release retained cluster`, reporting a different
claim or node set. Read-only checks found that the protected claim matched the original child
plan, and its bound Docker container ID matched the same running control plane. The separate
`cluster.hostbootstrap-demo...exposure` record was present in the same protected store. The node
verifier included that key in its node set. Both the cluster and registry remained owned and the
registry still had the same UID and one ready replica.
[Sprint 16.124](phase-16-cluster-lifecycle-and-cordoning.md#sprint-16124-recover-a-kind-cluster-with-an-owned-exposure-relay-done)
owns the fix. [Sprint 18.37](phase-18-recovery-and-migration.md#sprint-1837-validate-migration-reverse-with-a-retained-kind-exposure-done)
qualifies its use in migration reverse.

After both lower phases closed, a new Linux CPU checkout was prepared at
`/home/matt/hostbootstrap-phase24-20261219-registry-confirmation` at 14:29:43–14:29:45 UTC on
2026-12-19. All 1,592 authored files matched the workstation checkout, with aggregate SHA-256
`c064c150c325e64b0bb86ae45e21f7d604910ed9539cb6f1dee2b50809670871`. The guest had the same Git
revision and inventory from the start of the run. The earlier fixture still reported its original
registry Deployment UID, one ready replica, and the same protected registry payload. Its nested
VM UUID `92dd3fda-9518-46cd-b24c-ac8720f5aea2` and owner claim matched the retained provider record.
The VM's only added disk mapped that fixture's own `demo/.data` to the same guest path.
The new checkout's source inventory passed with 13 executable inputs and 27 test inputs. The
inventory SHA-256 was `55a631aaef2ef7ba40275cf083d35c4f76260ec0a1433be85e68b54225249c7e`.
On the workstation, the rebuilt demo package passed the two exact cases for the Linux CPU plan's
record membership and the image push's registry readiness receipt in 0.06 seconds. Demo
`fourmolu --mode check app src test` and `hlint app src` also passed.

The public `project init` in the fresh checkout built the host-native executable and exited 0
at 15:08:23 UTC. The default config's SHA-256 was
`e81280f8692b53a525a0c7274138f1b2d26bed55c34bc5dcfc97227f5a1d8282`. The fresh Production authority
store was absent. At 15:08:48–15:09:00 UTC, after verifying the previous fixture's still-running
registry and exact VM ownership, the dedicated guest stopped its non-ephemeral test VM and renamed
it locally to `hostbootstrap-phase24-registry-retained-20261219`. Its UUID, source-share mapping,
and all 91 checked protected records matched before and after. The new public Production Up started
at 15:09:10 UTC with the default managed VM name free and 31,913,308 KiB available in the 32 GiB guest.
Its root snapshot `9cbf93d03abf879c:41aa8ff0487ad5ababc10d8ccd4df2465aeb2704d2801e1371b86ed8fbc98a95`
used version 13 and declared exactly the VM, share, projected alias, Kind cluster, and registry as
recovery members. The new provider record was observed owned and running at generation 1, version 3.
The new nested guest had UUID `d1eac478-c2f3-4c92-9643-9fc9980bf83c`. Its image build pulled the
published CPU amd64 base at `sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08`.
At 15:52:51 UTC, BuildKit run `vj444as1v2japun9e308nlp72` was building the derived image in that guest.
The build completed in 28 minutes 2 seconds and ran the in-image source verification, Fourmolu,
HLint, readability check, and Cabal `-Werror` build. The local image ID was
`sha256:57d13a6450203b2a0bfbc2840d78f9f8f2346d681deaea76325c5f33fad16b2f`.
The new Kind control plane and exposure relay were running. The child plan's registry record was
owned at generation `1885022364631041`, version `1`, and payload SHA-256
`111d5e312ea789c589c68f96f71bc3505e4fd71b01561bc1fd858647534dfe28`. The complete protected record
SHA-256 was `8fc0ea6111aea9c16a9483abed58833286d635dac01ccc0e52db2e8743f4bcea`. The new Deployment
reported UID `07baa593-1bf4-4cf9-8b65-ba74ee4cb3a2` and one ready replica.

The public Production Up exited 0 at 16:32:54 UTC after 1 hour 23 minutes 44 seconds. It pushed the
same image digest to the private registry, observed a reachable web service, and completed the
accelerator daemon rollout. All six owned resource bundles, the complete protected registry bytes,
and the ready Deployment were confirmed before changing the config.

The config-changing Up at 16:33:15 UTC changed only the message, from config SHA-256
`e81280f8692b53a525a0c7274138f1b2d26bed55c34bc5dcfc97227f5a1d8282` to
`260c6c8a7dfb83b5f588013dc5a3d271db9c988dda72259d5f5d5bafb6d43483`. It had 21,263,192 KiB
available. The lease recorded `migrated` and the migration recorded `completed`. All six resource
bundles, the entire protected registry file, and the same Deployment UID with one ready replica
matched the predecessor. The subsequent forward capacity check reported 39 GiB available to satisfy
an 80 GiB storage budget and exited 1 at 16:33:20 UTC. The migration and its retained resources remain
available to the public reverse path.

The migrated `project down` ran from 16:34:15 to 16:34:28 UTC and exited 0. Before Down the guest
held the bound control-plane container `ab96e2fca932f4775919a3f2930b4c0417bfb532e406982d0abf7524141ae679`
and the recorded relay `f40f8d1a8c1492802691d4c02807b33f7953b2f1d52eec73e27b5519a4cef981`.
After Down only the routed cleanup fence remained in the cluster's protected entries. The exact
Kind and registry bundles recorded `released` and the same provider UUID read `STOPPED`. The provider,
share, alias and daemon bundles were still owned, as required for Down.

The migrated `project destroy` ran from 16:34:50 to 16:34:54 UTC and exited 0. All five declared
members were `released`. The registry retained its source plan, generation, version, and adapter,
and its released payload SHA-256 was `1de8904bf9568f6a9e6853939771ec08305f4cea2b1e5c73d08f27cd34df7c9c`.
The exact provider instance and storage volume were absent, the provider and share origin records
were gone, and the durable source directory was present. The separate Docker daemon was active and
its protected bundle remained byte-identical. The earlier renamed fixture remained stopped.

#### Remaining Work

None.

### Sprint 24.99a: Linux CPU Production declares exact recovery membership [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one consumer adoption and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Declare the Linux CPU Production stack's VM, share, projected alias, cluster and registry as the
exact durable set for recovery. Keep the normal reverse callbacks for an installed revision's
ordinary lifecycle.

#### Deliverables

- Declare the build, delivery, endpoint checks and cluster-contained workload actions without
  independent resource records. Select native reverse on the Incus provider and source share.
- Exercise the declared members and native adapter sites through the demo's authored plan builder.

#### Validation

Run the focused Linux CPU plan case and the demo source checks. The live Production migration and
release belong to the registry confirmation in Sprint 24.99.

On 2026-12-18, fourmolu 0.19.0.1 passed on both changed demo sources and HLint 3.10 passed on the
production module. The copied Linux CPU candidate matched all 1,592 source files from the working
tree, with aggregate SHA-256 `3607a285c8fc3c576c2414ea0bce05af6c6df2dcb105f64dadfb1fbd648eb1c2`.
The dedicated Linux CPU guest passed both focused demo cases in 0.10 seconds. The authored plan
declared the expected five records and the two native provider adapter sites. The image push case
also passed its registry readiness receipt assertion.

#### Remaining Work

None.

### Sprint 24.100: A cluster release carries the records of what the cluster hosted [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Plan`, `HostBootstrap.Lifecycle.Rooted`,
`HostBootstrap.Command.LifecycleEntry` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

The live child reverse reaches a hosted registry before its cluster, so an unproven removal left an owned record that no
later `project up` could succeed ([the rationale](rationale.md)).

#### Deliverables

- `canonicalPlanClusterHostedKernel` names, from the persisted snapshot, the operations of a frame that retain a cluster
  object when the released operation is `core:deploy-kind`.
- `releaseHostedResourceRecordsKernel` releases their owned records under the cluster node's prepared gate.
- The root's live reverse service calls both on the authenticated cluster release, before it records the cluster's own.

#### Validation

`core/hostbootstrap-core/test/TeardownSpec.hs`: "a cluster release carries the records of what the cluster hosted"
(release, replay, an unrelated owned record, no gate, and re-acquisition only at a newer generation); the spec passed
113 of 113. `core/hostbootstrap-core/test/ClusterBackendSpec.hs`: "a hosted registry is released only when its Deployment
or its cluster is gone" asserts the hosted set. No case drives the live service's call.

#### Remaining Work

None. [Sprint 24.99](#sprint-2499-the-demo-adopts-the-managed-registry-record-done) records the
live Kind and registry release.

### Sprint 24.101: The demo's Docker install and image build use the managed daemon [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
`core/hostbootstrap-core/src/HostBootstrap/DockerDaemon.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/test/ReconcileSpec.hs`, `core/hostbootstrap-core/test/ResourceRecordSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrap.DockerDaemon`,
`HostBootstrap.Lifecycle.ResourceRecord` (3; cap 3)
**Sprint budget**: one call-site adoption; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/readiness.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

`ensure-docker` acquires the daemon through `withPreparedDockerDaemon` and the image build holds its probe to the carried
handle, without `project destroy`, a repeated `project up` or recovery newly refusing ([the rationale](rationale.md)).

#### Deliverables

- The install node declares its effect preflight, observes the daemon's start before and after the install, and carries
  the settlement.
- The image build consumes `awaitManagedPlanReady` over the daemon report.
- A Docker unit that was never active, which systemd reports with an empty start, reads as inactive.
- The verifier of the complete record set passes over the preserved daemon's own record.
- Both image-build context stagers copy every repository path the Dockerfile copies from the context, so the quality
  package the core package depends on reaches the in-image build.

#### Validation

`demo/test/CommandsSpec.hs`: "the in-VM Docker daemon is a planned resource and the image build consumes its
plan-indexed Ready", under `cabal test hostbootstrap-demo-test` from `demo/`.
`core/hostbootstrap-core/test/ReconcileSpec.hs`: "a restarted Docker daemon is refused against the managed start
generation", which also reads the never-active status. `core/hostbootstrap-core/test/ResourceRecordSpec.hs`: "the
preserved daemon's own record is not a member of the stored set", which failed on the membership refusal before the
change. The empty start was read from `systemctl show` for an absent unit under systemd 255 on the build host. The
repeated up and the destroy over a daemon record are
`core/hostbootstrap-core/test/ChainSpec.hs`: "a project up after destroy keeps the daemon record and a restarted daemon
replaces it". The full `hostbootstrap-core-test` run under `-Werror` on
`linux-cpu` ran 6068 cases with two failures, both source pins over this work's new import and export; after the pins
were updated a focused rerun of them, the documentation validator and the cases above passed 57 of 57. `cabal test hostbootstrap-demo-test` from `demo/` passed 344 of 344. No virtual machine or guest daemon was used.

2026-12-16: both image-build context stagers (`runAuthenticatedDirectImageBuild` and `withAuthenticatedVmBuildSecrets`)
copy the quality tree beside the core and demo trees, which the live image build of Sprint 24.46's sequence needed and
refused without. `demo/test/CommandsSpec.hs`: "both build-context stagers carry every repository path the Dockerfile
copies from the context" reads each copy instruction of `demo/docker/Dockerfile` that takes a path from the context and
requires the two stagers to name it; with the VM stager's quality copy removed from a scratch copy it failed on “each of
the two stagers must copy the tree the Dockerfile takes: quality”, and it passes with both. "the Direct derived build
uses only the authenticated BuildKit channel" now orders the quality copy ahead of the style contract and the
Dockerfile's quality line ahead of its demo line. `cabal test hostbootstrap-demo-test` from `demo/` passed 351 of 351 in
15.93 seconds on a scratch copy of the tree, built under `-Werror`. The live image build over the repaired stagers is
Sprint 24.46's.

Live, on the Incus lane, in the runs Sprint 24.46 records. On 2026-12-14 the install node acquired the daemon in the
provider guest, a second `project up` in the same VM wrote no record, and after `destroy` the next `up` republished the
still-`owned` record for the daemon of the new VM. On 2026-12-16 the image build over the repaired stagers exited 0 with
its in-image `check-code` and warning-clean build, a second `project up` wrote no record (63 records before and after),
the daemon record stayed `owned` through `project down` and `project destroy`, and the `project up` after `destroy`
exited 0 with it `owned`.

The first live `up` after a `down`, 2026-12-16 on the linux-cpu guest over the republished cpu base (the nested VM
`hostbootstrap-demo-vm`): `project init --force` exited 0, the first `project up` exited 0 in 1 h 51 min (it pulled the
republished base inside the VM), `project down` exited 0 in 20 seconds, and the `project up` after it exited 1 five seconds
in, at the provider node, with a conflict on `core:deploy-vm` whose remedy reads “inspect the provider origin and stable
identity before retrying (inspect the instance's own owner claim)”: expected owner digest 090a218f…, observed 9b1e5a58….
Both digests reproduce from the provider-origin owner text, which joins the plan digest, the resource key, the generation
and the backend's semantic fingerprint. The retained VM carries the claim minted at generation 1 and the second `up`
observed the VM at generation 2, with every other part equal. The demo passed the prepared gate's fence as the provider's
generation, and the fence record of the plan had advanced from 1 to 2 while the `down` ran, because the lifecycle entry
fences the permits of a session of the plan that is still open before it runs the next verb. The refusal is therefore not
particular to this run: any `up` after a `down` observes a rotated fence. The core's own cases passed because their
provider fixture carries no instance claim. The nested VM was left stopped under its original owner claim, and the guest's records
hold the provider, the share, the guest alias and the daemon `owned` and the cluster and the registry `released`.
Sprint 24.113 owns the correction, and this sprint the live observation over it.

What followed the refusal, on the same day: the `project up` retried over the corrected build exited 1 within a minute
with “invocation command-… has already been consumed”; a `project down` exited 1 after six seconds, because the VM
the first `down` had stopped could not be entered (“Instance is not running”); with the VM started by hand a second
`down` exited 1 after eleven seconds at “release predecessor is not owned”; and `project destroy` exited 1 after four
seconds with “a durable reverse-root intent owns ordinary lifecycle admission”. The guest's demo state was saved to a
tarball in the guest and reset, as the earlier recovery was, and the sequence restarted from `init`.

2026-12-16 to 2026-12-17, the whole sequence over the landed checkout, on the same guest after a reset of its demo state, from a mirror of
the checkout made after Sprint 24.118 landed (the mirror carries a copy of the repository's Git metadata, which the image build's source
manifest requires), every command through `hostbootstrap run`: `project init --force` exited 0, the first `project up` exited 0 in
1 h 48 min and left 63 records, `project down` exited 0 in 19 seconds (115 records), the `project up` after it exited 0 in 1 h 18 min
(153 records), the second `project down` exited 0 in 24 seconds (205 records) and `project destroy` exited 0 in 45 seconds (254 records).
The `up` after the `down` reconciled the retained VM at the provider node, where the 2026-12-16 run was refused, and raised no
conflict. After the first `up`, after each `down` and after the `up` that followed the first `down`, the provider, its share, the guest
alias and the daemon were `owned`; the cluster and registry were `owned` after each `up` and `released` after each `down`. After
`destroy` the provider, share, guest alias, cluster and registry were `released` and the daemon `owned`, which is the preserved daemon
record, and the guest held no virtual machine, container or Kind cluster. The daemon record carries the number 1797462424, the instant
2026-12-16 23:07:04 UTC, 22 seconds after the VM booted again at 23:06:42 UTC when the `up` after the first `down` started it, so the
record that `up` left is the restarted daemon's and not the first daemon's. Earlier attempts that day ended on the Ubuntu security
archive (a 404, then a size mismatch of its package index reported as a mirror sync in progress) and on the guest checkout's missing Git
metadata; each was followed by a reset of the demo state and a restart from `init`.

2026-12-17, two further runs on the same guest over the same checkout, each from a reset of the demo state, provoked a refused
`project up` after a completed `project down` by replacing the stopped VM's owner claim with another text. Each began with
`project init --force`, a `project up` that exited 0 (1 h 20 min and 1 h 27 min) and a `project down` that exited 0 (17 and 14
seconds), which left the VM stopped, the provider, share, guest alias and daemon `owned` and the cluster and registry `released`.
The `project up` after the replacement exited 1 after five and three seconds at the provider node, with a conflict on
`core:deploy-vm` whose expected owner digest 9b1e5a58… met the replacement text and whose remedy reads “inspect the provider origin
and stable identity before retrying (inspect the instance's own owner claim)”. It acquired nothing: the VM stayed stopped, the six
resource records kept their states, and the attempt left 8 records.

The first of the two runs then followed the runbook's recovery. A `project down` with the claim still replaced exited 1 after four
seconds because the stopped VM could not be entered (“Instance is not running”), and listed the plan's twelve nodes as unsettled
work; that failure does not depend on the claim. With the claim restored, the VM started by hand and its agent answering, four more
`project down` runs (one with the claim replaced again while the VM ran) each exited 1 in six to nine seconds with “reverse child:
root refused NextNode: teardown: reverse descent refused: release predecessor is not owned”, the same twelve nodes unsettled and
18 to 20 more records each (132, 152, 170, 188 and 206 in all), and the VM stayed running. `project destroy` exited 1 after three
seconds each time it was tried, with “a durable reverse-root intent owns ordinary lifecycle admission”. A read of the store
afterwards found the kind-cluster node's settlement `failed` with the refusal's text, that node's operation at
`StepObservedTerminal` and no record at `EffectOutcomeUnknown`: the refusal was reported, the node stayed outstanding and each next
verb offered it again, which is the live confirmation Sprint 24.111 owed. The refusal cannot clear, because the cluster's record has
read `released` since the earlier `down`, and the guest's demo state had to be reset.

The second run took the other way out of the same state. With the claim restored, `project destroy` as the first command after the
refused `up` exited 0 in 43 seconds: it started the stopped VM to reach its retained children, deleted it through its retained
ownership record, and left the provider, share, guest alias, cluster and registry `released`, the daemon `owned`, and no VM,
container or Kind cluster. Before the replacement, a second `project down` on the project that was already down exited 0 after three
seconds and wrote no record (115 records before and after).

On 2026-12-19 UTC the dedicated Linux CPU KVM guest's real `docker.service` had three distinct
systemd invocation IDs and monotonically increasing activation markers. With the guest idle,
the first restart reported 16:38:44 UTC (`1797698324`). The guest clock was moved back ten minutes,
and a later restart reported 16:28:44 UTC (`1797697724`). After restoring the guest clock and NTP,
the next restart reported 16:38:45 UTC (`1797698325`). The guest and workstation clocks agreed
afterward, NTP reported synchronized, and the guest's Docker service was active with no containers.

The compiled daemon parser read those exact `systemctl` outputs. The production settlement code,
exercised against a fresh protected scratch store, accepted the first start, refused the backdated
successor with `resource settlement conflicts with its predecessor`, and preserved the predecessor's
bytes and store version. It then accepted the correctly ordered restart and advanced the store version.
Sprint 24.99 also observed the preserved daemon bundle byte-identical through both migrated reverse
commands on the worked demo.

#### Remaining Work

None.

### Sprint 24.102: A node's own released record is no grant prerequisite [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`
**Production modules**: `HostBootstrap.Command.LifecycleEntry`, `HostBootstrap.Lifecycle.Rooted` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

The first `project up` after a `destroy` was refused at the first child node whose own record the destroy had released
([the rationale](rationale.md)).

#### Deliverables

- The root's grant selection leaves out the node's own released record, as it leaves out an absent one.
- A released dependency still refuses the grant, and settlement still requires a strictly newer generation.

#### Validation

`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`: "a routed hosted registry record is acquired, released, and
acquired again over one store" was refused with "rooted probe prerequisite: resource is released" before the change and
passes with it. "a released prerequisite refuses the next grant and failed-Up cleanup refuses the foreign release"
still passes. The full core run is the one recorded in
[Sprint 24.101](#sprint-24101-the-demos-docker-install-and-image-build-use-the-managed-daemon-done). No live provider or cluster was used.

#### Remaining Work

None.

### Sprint 24.103: The Direct chain's registry is a managed record [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`, `demo/test/CommandsSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrap.Command.LifecycleEntry` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

The Direct chain declared no cluster object, so its registry had no release and no record
([the rationale](rationale.md)).

#### Deliverables

- The Direct chain's registry node declares its effect preflight and its `registry` Deployment at the cluster's state
  directory as the direct project container sees it, so the existing releases reach it.
- On a plan with an admitted Direct provider the root reads declared cluster objects of its own frame only. Plans
  without one are read as before.
- Both chains acquire the record and the push holds its probe to the carried handle. The unrecorded apply and probe are
  gone.

#### Validation

`demo/test/CommandsSpec.hs`: "the registry node declares the container cluster's exact registry Deployment" compares the
Direct declaration with the container cluster's runtime state directory. `cabal test hostbootstrap-demo-test` from
`demo/` passed 345 of 345 under `-Werror` on `linux-cpu`.
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`: "a Direct plan's hosted registry record cycles without a root
read of its container" runs up, destroy, up, destroy over one store with fake tools; its Direct description sits on a
step after the handoff, because the fixture cluster seals no dependency snapshot. With the root-read rule disabled it
fails. It and "a routed hosted registry record is acquired, released, and acquired again over one store", which asserts
the root does read there, passed. `core/hostbootstrap-core/test/CoverageManifest.hs` declares the added case. `cabal test all` from `core/` with
GHC 9.12.4 then passed 6070 of 6070 and the `linux-cpu` provider-live suite, and `cabal test all` from `demo/` passed.
No live cluster, registry or provider was used.

#### Remaining Work

None. [Sprint 24.99](#sprint-2499-the-demo-adopts-the-managed-registry-record-done) records the
live registry observation.

### Sprint 24.104: A registry release reads the executing frame's cluster state [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`
**Production modules**: `HostBootstrap.Cluster.Backend`, `HostBootstrap.Command.Child.Reverse` (2; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

A VM chain declares the registry cluster's state directory as the provider guest sees it, and the reverse runs in a
container that mounts it elsewhere. The release found no kubeconfig, deleted no Deployment and read the
superseded-cleanup fence from a store it had just created ([the rationale](rationale.md)).

#### Deliverables

- `releaseHostedRegistryDeployment` takes the retained project and profile, and where the declared directory is absent
  uses the executing frame's state directory for the same cluster name. Both child reverse paths pass them.
- The declaration, plan digest, lift, records and release checks are unchanged.

#### Validation

`core/hostbootstrap-core/test/ClusterBackendSpec.hs`: "a registry release reads the executing frame's cluster state
where the declared directory is absent" runs the hosted release case with the declaration naming a directory this frame
does not have, over fake `kubectl` and `docker`. With the selection disabled it failed with no `delete-object`; with it,
the `-p /registry/` selection passed 43 of 43.

On `linux-cpu` with GHC 9.12.4, `cabal test all` from `core/` ran 6071 cases with one failure and passed the
`provider-live` suite. The failure was the documentation validator: this change edits
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`, which
[Phase 16](phase-16-cluster-lifecycle-and-cordoning.md)'s `**Evidence covers**` includes, and the validator passed with
the earlier production sources restored. `cabal test all` from `demo/` passed the demo suite, 345 of 345, and its
`provider-live` suite. Its `hostbootstrap-core` suite then hung: after about 6.5 hours it had used 6.5 minutes of CPU
and held one unreaped child, and it was killed with SIGKILL. The hanging case was not identified. A re-run of that suite
alone from `demo/`, bounded at 5400 seconds, finished in 2,460 seconds with 6070 of 6071 passing and the same one
failure. `poetry run python -m hostbootstrap.check_code` passed and `poetry run python -m hostbootstrap.test_all` passed
387 of 387. No live cluster, registry or provider was used.

#### Remaining Work

None. [Sprint 24.99](#sprint-2499-the-demo-adopts-the-managed-registry-record-done) records the
live registry release.

### Sprint 24.105: Explicit consumer and outer-checkout roots [Done]

**Status**: Done
**Implementation**: `demo/test/RootSelection.hs`, `demo/test/NestedLayout.hs`, `demo/test/RootSelectionSpec.hs`,
`demo/test/Spec.hs`, `demo/test/PackageSpec.hs`, `demo/test/CommandsSpec.hs`, `demo/hostbootstrap-demo.cabal`
**Production modules**: none (0; cap 3)
**Sprint budget**: one new named contract, the root selectors; no production Haskell.
**Substrates**: linux-cpu
**Contracts checked**: [worked demo](../documents/operations/demo_runbook.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

A consumer that carries its own documentation and plan trees must not redirect a foundation inspection to itself, so the demo suite selects its own root and the outer checkout through two distinct, explicit selectors.

#### Deliverables

- A consumer-root selector and an outer-checkout selector, each producing its own type, chosen by the file that names the role and never by a walk toward documentation markers.
- A regression fixture for the nested layout: a temporary outer checkout holding a consumer with its own documentation and plan trees, where nearest-marker selection lands on the consumer and the selectors do not.
- The suite's inspections of itself take the consumer root; its reads of the foundation take the outer checkout.
- An absence guard that refuses a demo source selecting a root by documentation markers or handing a relative literal that climbs out of its package to one of the filesystem readers it lists. The list is closed and stated as such.
- Cases that hold each selector to the file that names its role, the canonical directory it yields however the path to it is spelled, and the private constructor of its type.

#### Validation

`RootSelectionSpec` under `cabal test hostbootstrap-demo-test` from `demo/`: "the consumer root is the package directory the suite runs in", "the outer checkout is the consumer's parent and holds the foundation package", "marker-only selection from a nested consumer lands on the consumer, and the selectors do not", "each selector refuses a directory that is not its root", "the outer checkout is the consumer's parent when that parent holds the foundation package, and only then", "a directory is selected by what it is, however its path is spelled", "a root is held only through its selector" and "no demo source selects a root by documentation markers or reads above its package by relative literal". With the suite registered and its own sites still on the marker walk, the last case failed on `linux-cpu` and named `demo/test/PackageSpec.hs` and `demo/test/Spec.hs` as marker selectors and ten parent-relative reads in `demo/test/CommandsSpec.hs`, while the four cases then registered before it passed. It passed once `PackageSpec`, the suite entry and six `CommandsSpec` cases took their roots from the selectors. The ledger row for the marker-only shape is deleted, and the last case is its absence guard.

Each case was shown able to fail by one change, made and then restored: a wrong consumer marker failed the first, a wrong outer marker the second, selecting the outer checkout by documentation markers or leaving the nested fixture without trees of its own the third, and a consumer selector that also accepts a subdirectory the fourth. Selecting the outer checkout by the two documentation trees, or by walking up to the nearest directory that holds the foundation package, failed the fifth. A consumer selector that does not canonicalize its directory failed the sixth. A root constructor added to the export list, and the outer checkout declared as an alias of the consumer root, each failed the seventh. A marker call or a parent-relative read put back in a demo source, a guard that matches nothing, and a guard list without the file probe, the two directory listings or the two source scans each failed the last.

`cabal build all` from `demo/` compiled warning-free under `-Werror` and `cabal test hostbootstrap-demo-test` passed 368 of 368 on `linux-cpu` with GHC 9.12.4. The six rebound cases, the "demo package" group, the Warp test component and the "root selection" group also passed in the demo directory as it stands, which carries a documentation tree and a plan tree of its own (27 of 27). The documentation gate and the governed-documentation case of `DocValidatorSpec` passed. No demo binary or service ran. On 2026-12-16 the same suite passed 369 of 369 over the landed tree in a scratch copy (the one added case is Sprint 24.101's build-context stager pin), and the "root selection" and "demo governance" groups passed 18 of 18.

#### Remaining Work

None.

### Sprint 24.105a: Independent consumer governance [Done]

**Status**: Done
**Implementation**: `demo/test/GovernanceSpec.hs`, `demo/test/NestedLayout.hs`, `demo/README.md`, `demo/AGENTS.md`,
`demo/CLAUDE.md`, `demo/documents`, `demo/DEVELOPMENT_PLAN`, `demo/quality/profile.yaml`, `demo/hostbootstrap-demo.cabal`
**Production modules**: none (0; cap 3)
**Sprint budget**: one call-site adoption, the common release at the demo root; no production Haskell.
**Substrates**: linux-cpu
**Contracts checked**: [worked demo](../documents/operations/demo_runbook.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Validate the complete demo documentation suite and its local plan through the common release at the demo root.

#### Deliverables

- The demo's entry documents at its root, `demo/README.md`, `demo/AGENTS.md` and `demo/CLAUDE.md`, the last equal to the second line for line once the audience words are mapped.
- `demo/documents`: an index, a documentation standard that adopts the common release, and one architecture, one engineering and one operations page, the architecture page ending in a nonempty Validation section. A page links only to another governed file, so the governed prefix resolves when it stands alone.
- `demo/DEVELOPMENT_PLAN`: the index with the sole status table, the local standard with its demo-specific contracts, the overview, the component inventory, the rationale, the deletion ledger and the ordered phases from zero, where local phase zero is Done on the evidence of its own gate and the later phases are Planned.
- The demo's `quality/profile.yaml`, declaring the release, the taxonomy, the eight topics, the source scope and the additive Validation-section rule.
- The suite's wiring: `hostbootstrap-quality` among the test suite's dependencies, and `GovernanceSpec` among its modules and in its entry, where the package conformance cases hold it.
- `NestedLayout` additions that copy the governed tree into a nested layout or a fresh directory, and that edit or write a copied file as strict UTF-8 bytes, refusing an edit that does not find exactly the one place it names.
- `GovernanceSpec`, nine controls, each built from a healthy copy and a controlled bad input: the live tree passes at the consumer root; the governed prefix validates alone beside an application that cannot build; a broken demo link, an overlay that drops the architecture broad category, an overlay with an unknown key and an overlay that enables a non-additive rule each fail at the demo owner while the outer checkout stays green; the local rule refuses an architecture page without its Validation section; the overlay keeps its strengthening and its declared scopes exist and are not empty; a link that leaves the consumer passes in place and fails in a relocated copy. A tenth case holds the refusal of an edit that does not find exactly one place.

#### Validation

`GovernanceSpec` under `cabal test hostbootstrap-demo-test` from `demo/`: "the demo's governed tree passes the common release at the consumer root", "the governed prefix validates alone in a clean workspace and ignores an unbuildable component", "a broken demo link fails at the demo owner and leaves the outer checkout green", "an overlay that drops the architecture broad category is refused at the demo owner", "an overlay with an unknown key is refused at the demo owner", "an overlay enabling a non-additive rule is refused at the demo owner", "the local Validation-section rule is enforced by the demo's overlay", "the demo's overlay keeps its strengthening and its declared scopes exist", "a link that leaves the consumer passes in place and fails in a relocated copy" and "an edit that does not find exactly one place refuses and leaves the file as it was". Every control that breaks an input first asserts that the unbroken copy of each root reports nothing, so a finding can only come from the edit. The standalone checker passed at the demo root through `cabal run hostbootstrap-quality -- docs --root ../demo` from `quality/`, with no demo binary, service or build, and at the repository root with the verdict it gave before the tree existed. The demo's own plan records that run and the governance group as the gate evidence of its first phase.

Each case was shown able to fail by one change, made and then restored: a link to a missing page in the documents index failed the first, a link that resolves only beside the package description and an unreadable profile in the relocated copy failed the second, a second or a missing occurrence of the edited link failed the third, an edit that no longer drops the broad category, no longer adds a key and no longer lists a common rule failed the fourth, fifth and sixth, an overlay that stops enabling its additive rule failed the seventh and the eighth, a declared source root the demo does not hold failed the eighth, every declared source scope emptied failed the eighth, and a README beside the relocated copy failed the ninth. An edit helper that accepts a text it finds nowhere, and one that accepts a text it finds twice, each failed the tenth. Making the two roots one directory, leaving the stand-in checkout empty and leaving the profile out of the copy failed the controls that depend on them.

`cabal build all` from `demo/` compiled warning-free under `-Werror` and `cabal test hostbootstrap-demo-test` passed 368 of 368 on `linux-cpu` with GHC 9.12.4. The documentation gate and the governed-documentation case of `DocValidatorSpec` passed. No demo binary or service ran. On 2026-12-16 the suite passed 369 of 369 over the landed tree in a scratch copy, the standalone documentation gate passed at the demo root and at the outer checkout, and the governed-documentation case passed.

#### Remaining Work

None.

### Sprint 24.106: Consumer checks and generated outputs [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Quality.hs`, `demo/src/HostBootstrapDemo/Commands.hs`, `demo/app/Main.hs`,
`demo/hostbootstrap-demo.cabal`, `demo/quality/scopes/demo-components.txt`, `demo/quality/scopes/demo-readability.txt`,
`demo/test/QualityRouteSpec.hs`, `demo/test/Spec.hs`,
`demo/test/CommandsSpec.hs`, `documents/engineering/code_check_doctrine.md`, `documents/engineering/derived_dockerfile.md`,
`documents/operations/demo_runbook.md`, `demo/documents/engineering/demo_quality.md`
**Production modules**: `HostBootstrapDemo.Quality`, `HostBootstrapDemo.Commands`, `Main` (3; cap 3)
**Sprint budget**: one call-site adoption; at most 400 added production Haskell code lines (blank and comment lines not counted).
**Substrates**: linux-cpu
**Contracts checked**: [worked demo](../documents/operations/demo_runbook.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Adopt mandatory checks, register Haskell and web components, hold every Haskell input of the two components to the structural policy through one roster, and regenerate bridge, bundle and binary from authored inputs.

#### Deliverables

- A complete input inventory: `demo/hostbootstrap-demo.cabal` declares in `extra-source-files` every non-Haskell file the image build reads (the Cabal project and editor files, the cluster configuration, the chart, the Dockerfile and daemon configuration, the web package description, sources and script, the browser package files, configuration and tests, the roster files and the compile-fail fixtures), and `demo/quality/scopes/demo-components.txt` names the two components, the executable and the test suite.
- Two rosters in `demo/quality/scopes/`: the components, and the readability roster, which names every Haskell input of the two components as a whole file and holds no Hard finding.
- `HostBootstrapDemo.Quality`: the pure plan `demoQualityPlan` of five legs in order (the source audit, or its verification of a staged manifest when the context carries no Git metadata, then the formatter, the linter, the structural check over the readability roster and the warning-clean build), the audit mode that refuses when neither Git metadata nor a staged manifest exists, and `demoCheckCode`, which resolves every tool through the enumerated set before any leg runs and then runs the legs through
  `runLegs`, which takes the capture as a parameter, stops at the first leg that cannot start or exits unsuccessfully and
  names it.
- The formatter, linter and build sequence removed from `HostBootstrapDemo.Commands`, and `demo/app/Main.hs` importing `demoCheckCode` from the new module and declaring the web and browser source roots beside `app`, `src` and `test` among the roots the shared check requires.
- `stageSourceManifest` at both image staging sites through one `stageBuildContext`, which also stages the Haskell trees and
  the style contract, writing the manifest the audit produced beside the demo sources before the authenticated source
  digest is measured, so the image's own check verifies the copied bytes against the audited checkout.
- `QualityRouteSpec`, twelve cases over real quality-package calls, temporary directories and a scripted leg runner: the plan
  order, the exact argument vectors, the audit mode, the bridge header against the real writer, a missing component, the
  generated-file refusals and the recognised output, the authored bytes the bridge leaves unchanged, the declared inputs,
  the roster, the location of the check body, the stop at the first leg that exits unsuccessfully or cannot
  start and the two staging sites.
- The `CommandsSpec` pins that named the removed functions or the repeated staging lines, re-seated on the plan value, on
  `HostBootstrapDemo.Quality` and on `stageBuildContext` with their titles kept, and a pin of the source roots the shared
  check requires.
- The controls a source-only workspace runs through the quality tools (a hard structural violation, a missing component, a generated file among the tracked sources, a missing required root and the authored bytes a build leaves unchanged), recorded with their status, host and wall time, and the documents that state the route.

#### Validation

On 2026-12-16 on native x86_64 Linux with GHC 9.12.4 and Cabal 3.16.1.0, offline and with warnings as errors: `cabal build all` from `demo/` exits 0 with no warning, and `cabal test hostbootstrap-demo-test` from `demo/` passes the whole suite, 405 of 405 in 21.59 seconds of test time, among them `QualityRouteSpec` 12 of 12 and the three `CommandsSpec` cases “the Direct derived build uses only the authenticated BuildKit channel”, “both build-context stagers carry every repository path the Dockerfile copies from the context” and “the demo registers its suite and test configuration through the harness seams”. The cases run the real quality-package calls over temporary directories, and the leg runner of `HostBootstrapDemo.Quality` over a scripted capture: a leg that exits unsuccessfully or cannot start ends the check, later legs are not run, and the refusal names the leg and its exit.

Through the project binary's check-code verb, run from `demo/` after `project init` on a mirror of the landed tree that carries a read-only copy of the Git metadata, with fourmolu 0.19.0.1 and hlint 3.10 on the path, the healthy tree ran all five legs and exited 0 (729 seconds over a cold build directory): the source audit printed 13 authored inputs for the executable and 27 for the test suite, the formatter and the linter reported nothing, the structural check ran over the roster with no Hard finding, and the warning-clean build with tests and benchmarks enabled succeeded; a sha256 over every file of `demo/` outside the build directory was identical before and after. Three controls were then applied to the working tree, run and restored byte for byte (cmp): a formatting violation appended to `demo/src/HostBootstrapDemo/Journeys.hs` stopped the formatter leg (exit 100) and the verb exited 3 in 19 seconds; a hard structural violation appended to `demo/src/HostBootstrapDemo/Web/Api.hs`, formatted so that the formatter and linter stayed silent, failed the structural leg with the finding READ003 Hard, decision depth 4 against a hard limit of 3, and the verb exited 3 in 57 seconds; and a missing `demo/web/src` stopped the shared check with exit 2 before the extension ran, naming the required source root.

Further controls of the same kind were run through the same verb on the candidate before the leg loop was made to take its capture as a parameter, and each was refused as designed: a renamed test suite failed the source audit with a missing and an unexpected component; the producer header prepended to the tracked `demo/web/src/Main.purs`, and a new hand-written module under `demo/web/src` that begins with it, each failed the audit with generated text outside its producer's output root; a checkout with neither Git metadata nor a staged manifest was refused; a staged manifest was verified and one appended byte in `demo/test/Spec.hs` was refused; and a missing formatter was refused before any leg ran. `QualityRouteSpec` holds the component, generated-file and audit-mode refusals on the landed tree, and the case “the check stops at the first leg that exits unsuccessfully or cannot start and names it” holds the leg loop.

Twenty-two single mutations, each applied alone, rebuilt where Haskell changed, run and restored byte for byte (cmp), each failed the case that names it and for its own reason: the plan, the audit mode, the producer header, the roster, the declared inputs, the check body and the staging sites (eighteen), and then a leg whose failure is printed and not returned, the source roots the shared check requires, the staging of the manifest and the staging at the second site. The sprint added 222 production Haskell code lines (351 non-blank, 390 physical; 75 removed) over three modules against the cap of 400 added production Haskell code lines. fourmolu 0.19.0.1 and hlint 3.10 are clean over the changed modules. The readability roster measures 0 Hard findings. The documentation gate passes at the repository and `demo/` roots, the governed documentation case passes and the recorded covers digest of each of the 22 Done phases that records one is unchanged. Boundaries: the shared common action observes the required source roots and runs no shipped tool, so the audit and structural legs are the extension's until a core change runs them; the bundle's first regeneration from authored inputs and the image build's first check-code are observed by the closure campaign of Sprint 24.108.

#### Remaining Work

None.

### Sprint 24.107: Demo browser and mutation evidence [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Journeys.hs`, `demo/src/HostBootstrapDemo/Web/Server.hs`,
`demo/src/HostBootstrapDemo/Commands.hs`, `demo/hostbootstrap-demo.cabal`, `demo/quality/scopes/demo-readability.txt`,
`demo/test/JourneySpec.hs`, `demo/test/Spec.hs`, `demo/test/CommandsSpec.hs`, `demo/test/WebServerSpec.hs`,
`demo/test/golden/journeys/list-hello-world-daemon.json`, `demo/test/golden/journeys/list-hello-universe-daemon.json`,
`demo/test/golden/journeys/list-hello-world-nolane.json`, `demo/test/golden/journeys/capture.json`,
`demo/test/mutations/mutations.tsv`,
`demo/playwright/playwright.config.ts`, `demo/playwright/routed.ts`, `demo/playwright/tests/browser.spec.ts`,
`demo/playwright/tests/request.spec.ts`, `quality/scopes/24.yaml`, `DEVELOPMENT_PLAN/legacy_tracking_for_deletion.md`,
`documents/engineering/web_service_testing.md`, `documents/operations/demo_runbook.md`,
`demo/documents/architecture/demo_service.md`, `demo/documents/operations/demo_operations.md`,
`demo/DEVELOPMENT_PLAN/system-components.md`
**Production modules**: `HostBootstrapDemo.Journeys`, `HostBootstrapDemo.Web.Server`, `HostBootstrapDemo.Commands`
(3; cap 3)
**Sprint budget**: one call-site adoption of the routed contract; at most 400 added production Haskell code lines (blank and comment lines not counted).
**Substrates**: linux-cpu
**Contracts checked**: [worked demo](../documents/operations/demo_runbook.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Register rendered Overview, Budget and Status contents, message variants, accelerator success/refusal, marker read/write/absent/method refusal and unknown routes.

#### Deliverables

- `HostBootstrapDemo.Journeys`, the roster authored apart from any run: seven surfaces and eleven journeys of one
  message variant, five browsed (`overview-content`, `budget-content`, `status-content`, `tabs-navigation` and either
  `accelerator-add` on a lane with a daemon or `accelerator-unavailable` on a lane with none) and six requested
  (`accelerator-refusal`, `budget-api`, `bundle-served`, `marker-lifecycle`, `marker-method-refusal` and
  `unknown-route`), each with its actor, variants, named assertions and declared effects. A variant implies 24 cases on
  `linux-cpu`: the five browsed journeys on three engines and nine requested variants on the request client. The module
  also holds the pure values the supervisor runs on: the runner's argument vector for listing and for running, the web
  pods' log vector, the split of a log into journal lines, the stored-marker witness, the parse of the project binary's
  digest, the served-message check and the receipt and refusal renderings.
- The service's own witness in `HostBootstrapDemo.Web.Server`: a total `routeOf` from method and path to one of eight
  routes (the marker route split by method, and one route for every other path), `demoServedRoutes` read from the same
  type, and `servedApp`, which names the serving binary's digest in `x-routed-deployment` on every response and writes
  one JSON line per request, with route, status, host, user agent, run token and deployment, to standard output before
  the response is sent. The page's head names an empty icon, so a browser's own icon request is not an unmatched route.
  The web role writes the served routes beside the marker before it reports ready, and measures its own executable.
- The supervisor, `assertE2EInVM` through `closeE2E`, which takes the runner of one leaf command as a parameter, so the
  whole closure runs without a cluster, and closes the case only through the routed contract: it measures the project
  image's binary, refuses a service that answers another variant's message, removes the marker, reads the served routes,
  admits the runner's own listing against the roster, runs the browsers, reads every web pod's log and the marker, and
  closes the run with `closeRun`, which refuses a missing, foreign or unjournaled case whatever the runner's exit code.
  A clean close prints one receipt per journey, variant and engine, the pure `e2eVerdict` fails the case with the
  refusal and passes it only on a closure, and no zero exit maps to a pass.
- The browser project: `playwright.config.ts` in the shape of the core fixture's (no retries, one worker, `forbidOnly`,
  the JSON reporter and the projects `chromium`, `firefox`, `webkit` and `request`), `routed.ts` byte-identical to the
  fixture, and `tests/browser.spec.ts` and `tests/request.spec.ts`, the browser and request journeys. Each body is one
  routed test that reports its first response and names each assertion it executes: the heading, the configured
  message, the budget line, the fit verdict, the pod line, the four tabs, the accelerator sum, backend and artifact or
  the unavailable report, the marker absent, written and read, the refused methods and the unknown routes.
- `JourneySpec`, twenty cases over the real service on a real socket and the real contract: the roster spelled out
  apart from the code that builds it, the recorded listings admitted and each deviation of them refused by name, the
  served routes equal to the declared surfaces, the journal, the deployment header of every response and the page's
  empty icon, the budget contract in the group “BudgetContract”, the marker contract, the unknown routes, a complete
  set of journeys closing into 24 receipts, the exit-zero refusals (another run, another deployment, a skipped
  assertion, a missing result, an unstored marker, an undeclared request and a failed attempt), the supervisor's
  helpers and source shape, the supervisor itself run against the real service with every command it sends to the
  cluster answered from a script, in the group “E2ESupervisor” of six cases (a healthy run and its verdict, a non-zero
  exit over a clean report, an unreadable stored marker, another variant's message, another binary's journal, and a
  failing or unrunnable step), the wiring of the service's witness, the specs held against the recorded listings and
  the runner's configuration, and the mutant catalog. The `CommandsSpec` pin of the runner's argument vectors is
  re-seated on the new vectors with its title kept.
- Three listings of `playwright test --list`, one per row and lane, from the published base image's Playwright, with no
  cluster and no browser (`demo/test/golden/journeys/list-hello-world-daemon.json`, `list-hello-universe-daemon.json`
  and `list-hello-world-nolane.json`), each of 24 cases: five for each browser project and nine for the request
  project. `demo/test/golden/journeys/capture.json` records the Playwright version and the SHA-256 of the four browser
  inputs the listings were recorded from, so a changed input fails the suite until the listings are recorded again.
- The reviewed mutants in `demo/test/mutations/mutations.tsv`: `route-budget-renamed` renames the budget route's path
  and `budget-cpu-lowered` lowers the declared cpu budget. Each is applied alone in an isolated copy outside the
  working tree and is killed by the group “BudgetContract” at the assertions `GET /api/budget status` and `budget cpu`.
- `quality/scopes/24.yaml`, naming the phase's commands, cases, mutants, tool pins, inputs and oracles; the runbook, the
  web-service testing document and the consumer's service and operations documents state that a case closes only with
  a receipt per journey, variant and engine; the ledger row for the exit-only assertion is deleted; and
  `demo/playwright/routed.ts` joins this phase's evidence covers, with `demo/quality`, those of the three acceptance
  phases that name the browser project.

#### Validation

On 2026-12-16 on native x86_64 Linux with GHC 9.12.4 and Cabal 3.16.1.0, offline and with warnings as errors: `cabal build all` from `demo/` exits 0 with no warning, and `cabal test hostbootstrap-demo-test` from `demo/` passes the whole suite, 405 of 405 in 21.59 seconds of test time, among them `JourneySpec` 20 of 20 (the group “BudgetContract” 1 of 1 and the group “E2ESupervisor” 6 of 6), `WebServerSpec` 17 of 17, `QualityRouteSpec` 12 of 12 and the argument-vector case of `CommandsSpec`, “the e2e and registry-restart probes are argument vectors with no shell”. The cases hold every input of the closure that a host with no cluster and no browser has. They start the real service on a loopback socket, drive it with a raw HTTP client and close the real routed contract over what it journaled and stored, so a service that journals nothing, names no deployment, serves a declared route under another method, gives its page no empty icon or answers before it journals fails them. The supervisor itself, `closeE2E` with `e2eVerdict`, runs against that service with every command it sends to the cluster answered from a script, so a supervisor that ignores the runner's exit code, leaves the stored marker unobserved, lets a stale variant through, drops a closure refusal or maps a refusal to a pass fails the group “E2ESupervisor”. A roster, a listing, a runner configuration or a browser spec that departs from the 24 triples of journey, variant and engine that the test enumerates for each row, or from the digests recorded in `demo/test/golden/journeys/capture.json`, fails the case that holds them.

Each case was shown able to fail. Thirty single mutations of the sprint's first delivery and twenty more of its repair were applied one at a time to the working tree, rebuilt where Haskell changed, run against `JourneySpec`, the argument-vector case of `CommandsSpec`, `QualityRouteSpec` and `WebServerSpec`, and restored byte for byte (cmp); each was killed at the case that names it and for its own reason. Authored inputs: a recorded listing naming another variant or another worker count, a browser spec naming an assertion the roster does not, a request spec that drops or renames a variant or waits on a timer, a comment added to the copied fixture or to a browser input after the listings were recorded, one retry allowed, sixteen workers, parallel files, `forbidOnly` off or another reporter in the runner configuration, a request project that matches every spec, a mutant naming an assertion the suite does not hold, a mutant preimage that occurs twice, the mutant catalog no longer a declared Cabal input and the new module in no readability roster. Service: the marker write route spelled as another method, the other methods on the marker path falling to the unmatched route, any path under the bundle served as the bundle, the journal flushed on another handle or written after the response, another name for the deployment header, a constant in place of the binary's digest in two spellings, an empty routes file, the page no longer naming an empty icon, the refused methods advertising only GET, another body for the unmatched answer and a journal line with no run token. Roster and supervisor: a variant dropped from the unknown-route journey, another spelling of the receipt line, a stray unmatched request declared by the page journeys, a marker lifecycle that no longer claims to store, a pod log read from its last ten lines, the client container on the host network, an uppercase digest accepted, a served message of another variant accepted, a stored marker not compared with what a write stores, the refusal list cut at forty-one lines, a count of ignored log lines that includes the journal lines, a pass mapped from a zero exit, another node-modules path in the runner's arguments, and in the supervisor the runner's exit code never consulted, the stored marker never observed, a stale variant let through, every closure refusal dropped and a refusal mapped to a pass in two spellings. The changed request match, the dropped variant and the renamed variant were run once more with the three listings recorded again and their digests recomputed, so that only the independently authored roster could refuse them, and the contract refused each as an unexpected or a missing case.

The two reviewed mutants of `demo/test/mutations/mutations.tsv` were each applied alone to an isolated copy of `core/`, `demo/` and `quality/` outside the working tree (a cold build of 468 s), built, run and reverted byte for byte: renaming the budget route's path was killed at the assertion “GET /api/budget status” (expected 200, got 404) in 10 s and lowering the declared cpu budget from 6 to 1 at “budget cpu” (expected 6, got 1) in 11 s; neither survived, failed to compile, timed out or failed at another assertion.

The three listings of 24 cases each (the hello-world row with and without an accelerator lane and the hello-universe row) were recorded on 2026-12-16 from the listing output of Playwright 1.66.0 in the cpu base image that Sprint 23.14 republished, docker.io/tuee22/hostbootstrap@sha256:7d324a5188a8b25dbd538321019243f02d3db3e1e90d331ae45958392e55c9c3, with no cluster, service or browser, so that every spec was loaded and transpiled, and over the final bytes of the browser inputs whose digests the capture records. They replace listings recorded earlier the same day from Playwright 1.65.2 in the base image then published, which differed from them only in the reporter's shape (the browsers' user agents, the place of each screen field and an empty list of web servers on each project) and in the two timing fields. The demo's decoders, and the case that ties the listings to the capture's version and to the digests of the four browser inputs, admitted the new listings unchanged: `JourneySpec` passed 20 of 20 over them and the suite 405 of 405. fourmolu 0.19.0.1 and hlint 3.10 are clean over the changed modules, and the readability measurement of the owned roster exits 0 with no Hard finding. The documentation gate passes at the repository and `demo/` roots, the governed documentation case passes and the recorded covers digest of each of the 22 Done phases that records one is unchanged. The recount of the rest is 466 Hard measurements in 140 bindings (470 in 143 before). The three production modules grew by 376 added code lines (474 non-blank, 523 physical; 69 removed) against the cap of 400 added production Haskell code lines. Boundary: the supervisor's container calls, the TypeScript journeys in each engine, the equality of the pod's own executable digest with the image's copy and the first receipts per engine and per variant need a cluster and a browser, so the consumer closure campaign observes them, and it records the three listings again whenever the published base's Playwright differs from the one they carry.

#### Remaining Work

None.

### Sprint 24.108: Consumer closure campaign [Done]

**Status**: Done
**Substrates**: linux-cpu
**Contracts checked**: [worked demo](../documents/operations/demo_runbook.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md), [web service testing](../documents/engineering/web_service_testing.md).

#### Objective

Use the public bootstrapper for case repair, resume, the complete declared matrix, project lifecycle and cleanup on linux-cpu.

#### Deliverables

A complete linux-cpu campaign receipt on the final candidate, earlier failure-repair receipts, and observed deletion of every run-owned resource.

#### Validation

Run the demo docs, mandatory static gates and the configured matrix. Reconcile every required terminal identity, demonstrate failure-only selection, close on a fresh final candidate and record clean teardown.

On 2026-12-20 the native Linux candidate passed the Python code checks and all 463 Python tests.
The demo authored-source inventory admitted 13 executable inputs and 27 test inputs. These observations
precede the final campaign.

The published CPU amd64 base at `sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08`
reported Playwright 1.66.1. Three new `playwright test --list --reporter=json` captures each retained
five cases per browser engine and nine request cases. These are the hello-world daemon, hello-universe
daemon and hello-world no-daemon fixtures. All four authored browser input digests and the declared
case identities matched the previous capture. The listing containers had no cluster or network.

The final campaign began on 2026-12-20 with covers digest
`197227ec3a634ea9ec93003d0e01ed4030ab748e0252cd3c2757314ddb0fbf1b`. The standalone documentation check
passed at both the repository root and the independent demo root. The two Python host-static legs
passed, including 463 tests in 13.29 seconds with 100% coverage. Before live setup, all 1,592 authored
paths in the independent Linux CPU copy matched the candidate at tree digest
`b419f58b6d24619d37f60eed51ed089078e8276ff8fa410adbbc2f8c538bd816`.

From `demo/`, `cabal build all` passed with GHC 9.12.4 and Cabal 3.16.1.0. The dedicated
`cabal test hostbootstrap-demo-test` passed all 407 cases in 53.50 seconds. Fourmolu 0.19.0.1 and HLint
3.10 passed their respective complete demo source selections. The authored-source inventory reported
13 executable inputs and 27 test inputs, and the structural roster reported zero Hard findings across
28 inputs.

The native `core/` host-static leg passed. `cabal test all` reported 6,336 core tests in 4,968.66
seconds, the default provider-live component verdict, one core-prefix control in 64.00 seconds, and
three source-inventory controls in 0.02 seconds. The opt-in provider-live fixture was outside this
static selection.

The native `demo/` host-static leg also passed. Its `cabal test all` completed the demo and provider
components, one core-prefix control in 78.93 seconds, three source-inventory controls in 0.06 seconds,
and all 6,336 core tests in 4,969.22 seconds. Together with the two Python legs this completes the
four-command host-static gate for the campaign's candidate.

The final candidate's unmodified “BudgetContract” case passed in an isolated copy. Both approved mutants
from `demo/test/mutations/mutations.tsv` rebuilt and failed that exact case at their designated assertions.
`route-budget-renamed` failed `GET /api/budget status` in 15.63 seconds, and `budget-cpu-lowered` failed
`budget cpu` in 16.97 seconds with expected 6 and observed 1. Each source file was restored byte for byte
before the next check.

On the dedicated `linux-cpu` guest, Ubuntu 24.04.5 x86_64 with Linux 6.8.0-151, 10 vCPUs and 31 GiB
of visible memory, the public `project init` passed in 52 minutes 33 seconds from a fresh per-project
Cabal store. The resulting Production config measured SHA-256
`a02cae4232d08f52cf91775628118173e6be4fb45b186858015980e98b0bd3c2`. The guest had 111 GiB of free disk
after initialization.

The independent public demo `check-code` completed all five steps in 26 minutes 22 seconds. It
admitted 13 executable inputs and 27 test inputs, passed Fourmolu and HLint, analyzed 28 inputs in the
structural check, and completed the warning-clean build with tests and benchmarks enabled. The
working copy's 1,592 authored paths matched before and after at tree digest
`b419f58b6d24619d37f60eed51ed089078e8276ff8fa410adbbc2f8c538bd816`.

The public Production `project up` passed in 127 minutes 9.80 seconds. The nested Incus instance had
UUID `ef548df4-56e4-4b97-887e-629d911290f3`. Its Docker pull verified the published CPU amd64 base digest
`sha256:31918a62f615d952d561d6c80cebbd79c0de7d02c7ff94539aaad71a4d4c2f08`. BuildKit run
`i2whiapsdj9kg6fwnjlkkqro1` completed in 44 minutes 51 seconds and produced the local and subsequently
pushed image `sha256:55cdfb8a499c308b0039d1d11c91217d894c0739f0fcc36344a6fe5f8ce6be4c`.
The public command regenerated the bridge from authored inputs and verified the exported binary,
config, public keys and web bundle. The image build verified the staged source, ran all five in-image
`check-code` steps, and rebuilt the PureScript application and its 99.9 kB JavaScript bundle. The
registry bucket was created and the registry and accelerator daemon rolled out. The web Deployment
`863726d9-0885-4f28-b3a3-a7e220738a35` had one ready replica. A direct `sha256sum` of its executable
and one in a fresh container from the local image both measured
`57012f5d3f470c9a97e130366ee05812a0b014c32bca2cadd660d6759e2fae73`.

The public `project down` passed in 26.66 seconds and left the exact Production VM stopped.
`project destroy` passed in 52.02 seconds and removed its instance and storage volume. Protected
records reported the provider, share, guest alias, cluster and registry released. The Docker daemon
record retained ownership under its separate lifecycle policy. The outer guest reported no Docker
containers or Kind cluster and listed only the pre-existing stopped Incus fixture and its volume.
The authored tree again matched the candidate digest. The campaign's generated Production config
still had its original digest and was removed from the scratch checkout before `test init`, which
passed in 5.19 seconds and wrote the test config.

The generated test config measured SHA-256
`8a88f68edd459803fe6ffa8a60cabc4615fea91ce489842a6ba798fbab43136b`. The public
`test run --gate worked-demo all` admitted the declared selection of ten rows and generated the first
`hello-world` run configuration for `run-66b5eed8d6e4`.

Both `hello-world` derived images completed. BuildKit recorded 50 minutes 13 seconds for
`sja3xm6z1rxjii4m3357rqpij` and 48 minutes 14 seconds for `0aozxynkuqh7dv8t9qpgzfrcb` across the two
guest generations. At 20:15 UTC the harness admitted `hello-universe` as `run-75ff76a7fd73`.
The outer guest's `.test_data` listing contained only that new run.

That matrix stopped there when its session ended, and left no run data. On 2026-12-21 at 14:49 UTC the same
candidate was run again from the same guest checkout. A per-file comparison of the 1,592 authored paths
found one difference from the host tree, this plan document, and the covers digest of the host tree still
measured `197227ec3a634ea9ec93003d0e01ed4030ab748e0252cd3c2757314ddb0fbf1b`. The relaunch rebuilt the project
binary, and the operator test configuration of the earlier init was kept: a second init refused to overwrite it
and exited 1, as designed. The public `test run --gate worked-demo all` admitted the declared selection of ten
rows and generated the run configurations `run-b2e51ab39330` for `hello-world` and `run-bcdae2513ef5` for
`hello-universe`.

The gate reported 10 of 10 rows passed and the full-run verdict that it passed all 10 expected rows, with exit
status 0 at 20:57 UTC, 6 hours 8 minutes after the relaunch. Both variants passed pristine-bootstrap, web-build,
e2e-tabs, registry-persistence and durable-readback. The pristine-bootstrap case built the project binary
host-native in the VM, built the project image there and verified the exported runtime, config, public keys and
web bundle. The image build regenerated the PureScript bridge from authored inputs four times, twice for each variant.

The browser journeys printed receipts for run 8e9fbdac6ddf301b (`hello-world`) and run 86914056ab13957e
(`hello-universe`) under the one deployment `072ade02960dfd81f5385717e58fee0f636f71e5b229be4bc60ab602940e9b19`. Each
variant has receipts in Chromium, Firefox and WebKit for the accelerator add (5 hits), the budget content, the
overview content, the status content and the tab navigation (3 hits each), and request receipts for the
accelerator refusal, the budget API, the served bundle, the marker lifecycle, its two method refusals and the three
unknown-route cases. Each variant ran its five cases on its own fresh live infrastructure, and the harness
destroyed the nested VM through its retained ownership record after the last row.

After the report the guest listed no demo VM, no Docker container and no Kind cluster, and the harness's
test-data directory was empty. Only the demo's authority records remained in its project state. The earlier
observations of this sprint on the same candidate, the equality of the pod's and the image's executable digest
and the image build's five in-image checks, stand beside this run.

#### Remaining Work

None.

### Sprint 24.109: Declare the demo's phase gates [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Config.hs`, `demo/test/ConfigSpec.hs`, `demo/test/SourceGuard.hs`, `README.md`,
`documents`, `demo/documents`, `demo/DEVELOPMENT_PLAN`
**Production modules**: `HostBootstrapDemo.Config` (1; cap 3)
**Sprint budget**: one call-site adoption, the demo's phase-gate declaration; at most 60 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Make the demo's aggregate runnable under the phase-gate rule that the public `test run` now enforces: the whole matrix runs only under a declared gate. Until this sprint lands the demo declares no gate, so its aggregate and every documented command that runs it is refused, while its exact case selectors still run. The live aggregate under a declared gate belongs to the acceptance phases that name it. `documents/engineering/durable_windows_runs.md` (which re-owes the host-tools phase), `CLAUDE.md`, `AGENTS.md` and the user's Claude durable-run guard each name or match the aggregate command; they are decisions for the user, not edits this sprint makes.

#### Deliverables

- A `projectFullSelections` method in `demo/src/HostBootstrapDemo/Config.hs`, defined as `demoFullSelections`, declaring one `FullSelection` for each of four phase gates named after the phase that authorizes them, in this order: `worked-demo` (any supported outer host, through the universal `linux-cpu` realization), `apple-silicon` (a native Apple Silicon host), `nvidia-gpu` (a native Linux host with an NVIDIA GPU) and `windows-wsl2` (a native Windows host with WSL2).
- Every gate carries the same roster, `pristine-bootstrap`, `web-build`, `e2e-tabs`, `registry-persistence` and `durable-readback`, written out beside the declaration in registry order and never derived from the case registry, so that a registry that gains, loses or reorders a case is refused by the public admission until the roster is reviewed. Each gate names its host and the operator test configuration that `test init` writes as its prerequisites, and states a cost that points at the dated durations recorded in the phase owning the gate instead of repeating a number. The two default variants make ten rows under every gate.
- A group named DeclaredPhaseGates in `demo/test/ConfigSpec.hs` with four cases: the four gates in order; the roster equal to the registered case ids, with a dropped, reordered or extended roster differing from it and a duplicated id refused by the constructor; the roster spelled out in the source rather than derived from the registry; and prerequisites on every gate with a cost that repeats no number. The source reads go through a new `readUtf8` in `demo/test/SourceGuard.hs`, which decodes strictly as UTF-8 and names the path when it cannot.
- `test run --gate <gate> all` in the gate and evidence commands of this phase and of the three acceptance phases, and in every document that still names the demo's ungated aggregate: `README.md`, `documents/README.md`, `documents/architecture/durable_state.md`, `documents/architecture/hostbootstrap_core_library.md`, `documents/engineering/authoring_project_binaries.md`, `documents/engineering/composition_patterns.md`, `documents/engineering/derived_dockerfile.md`, `documents/engineering/derived_project_standards.md`, `documents/engineering/dhall_topology.md`, `documents/engineering/testing.md`, `documents/operations/demo_runbook.md` and any governed document under `demo/` that names the aggregate.

#### Validation

On 2026-12-16 on native x86_64 Linux with GHC 9.12.4 and Cabal 3.16.1.0, offline and with warnings as errors: `cabal build all` from `demo/` exits 0 with no warning, and `cabal test hostbootstrap-demo-test` from `demo/` passes the whole suite, 405 of 405 in 21.59 seconds of test time. `ConfigSpec`, in the group “DeclaredPhaseGates”, holds the four cases of the deliverable: “the declared phase gates are four, in order”, “every declared phase gate roster equals the registered case ids in registry order”, “the declared phase gate roster is spelled out, not derived” and “each declared phase gate carries prerequisites and a cost”. Each case was shown able to fail: eleven single changes were made one at a time and restored byte for byte (cmp), and each failed the case that names it and for its own reason: the first two gates swapped, “web-build” and “e2e-tabs” swapped in the roster, a roster built from the registry argument, a roster built by splitting words, prerequisites emptied, the host prerequisite dropped, a blank cost, the empty default restored, a declaration that names the registry's own roster, a source read pointed at an executable (refused by name as invalid UTF-8) and a cost that repeats a number.

Through the project binary on the landed tree, “test run all” exits 1 and says the whole matrix needs a declared phase gate; after “test init”, “test run all --gate no-such-gate” exits 1 and names the four declared gates, worked-demo, apple-silicon, nvidia-gpu and windows-wsl2; a gate beside one case exits 1 with “--gate authorizes only the whole matrix; drop it to run one case”; and a variant beside the whole matrix exits 1 with “--variant selects one row of one case and cannot be combined with the whole matrix”. No declared gate was run, because each acquires real infrastructure: the closure campaign of Sprint 24.108 and the acceptance phases own those runs. `documents/engineering/durable_windows_runs.md`, CLAUDE.md, AGENTS.md and the user's durable-run guard still name the older spelling and stay decisions for the user, as the objective says.

The sprint added 29 production Haskell code lines (43 non-blank, 48 physical) in one module against the cap of 60. fourmolu 0.19.0.1 and hlint 3.10 are clean over the changed modules. The documentation gate passes at the repository and `demo/` roots, the governed documentation case passes and the recorded covers digest of each of the 22 Done phases that records one is unchanged.

#### Remaining Work

None.

### Sprint 24.110: A fresh project up rebinds the run a project down retained [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`, `core/hostbootstrap-core/test/LifecycleSpec.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Mode`, `HostBootstrap.Command` (2; cap 3)
**Sprint budget**: one call-site adoption; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`,
`documents/operations/demo_runbook.md`

#### Objective

A fresh `project up` after a settled `project down` rebinds the Production lease that Down retained. Run-lease admission
accepts a bound lease for Up exactly when the intent row is a version-3 Down terminal that recorded that lease's exact
version and bytes, deletes the terminal row under a fresh broker generation and rewrites the lease unbound
([the rationale](rationale.md#a-fresh-up-rebinds-the-lease-a-terminal-down-retained)). An in-flight reverse intent, an
Open run, a moved lease and a frozen or migrated lease keep refusing.

#### Deliverables

- Production run-lease admission admits a bound lease for Up exactly when the intent row is a version-3 Down terminal that
  recorded that lease's version and bytes.
- `project up` classifies a durable reverse-root refusal as a fresh invocation and leaves the in-flight decision to root
  admission, which refuses every row that is not a terminal Down.
- The reverse-root source pins count the new references.
- The durable-state and lifecycle documents and the rationale state the rebinding.

#### Validation

Every run below was made on 2026-12-15 and 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS (Linux 7.0.0-44-generic) with
GHC 9.12.4 and Cabal 3.16.1.0, offline and under `-Werror`. The primary cases are in-process over a real protected
store. The fixture-process cases corroborate them, because they run compiled fixture executables.

`core/hostbootstrap-core/test/LifecycleSpec.hs`: "a fresh Up rebinds the bound lease a terminal Down retained" builds the
terminal Down with the real reverse-root kernel, enters `withProductionRoot` for Up once, and observes the lease unbound
at an epoch above the Down's target, the intent row absent, the Production mode at the new epoch, the snapshot record
unchanged and the project journal open. Under "a fresh Up refuses a bound lease that is not the lease the terminal Down
recorded, leaving the store unchanged", the cases "the retained lease moved to another version" and "the lease at the
recorded version holds other bytes" keep the `ModeLeaseNotBindable` refusal with no entry and an identical store image.
Under "only a fresh Up rebinds the bound lease a terminal Down retained, and Down and Destroy keep their refusal", the
cases "Down refuses the retained lease without changing any record" and "Destroy refuses the retained lease without
changing any record" enter `withProductionRoot` for each reverse verb over that same store and observe the same refusal,
no entry and an identical store image. The existing "a refused fresh Up preserves the existing Open bound run at its
recorded epoch" and the frozen and migrated fresh-Up cases in `core/hostbootstrap-core/test/AuthoritySpec.hs` keep
theirs.

`core/hostbootstrap-core/test/CLISpec.hs`: "project up after project down rebinds the retained run and a later destroy
still settles it" runs `up`, `down`, `up`, `down`, `destroy` through the public entry: two acquisitions, the intent row at
version 3 after each `down` and absent while the second `up` stands, and version 6 with no Production mode left after the
destroy. "project up after a failed project up and its project down rebinds the retained run" runs the operator's recovery
from a failed `up` that the demo runbook describes: a step that fails once, `down`, a fresh `up` that rebinds the
retained run, runs that step again and leaves no intent row, and a `destroy` that leaves no Production mode. "project up
after a refused rearm leaves a store the next up and destroy settle" runs the second `up` over a changed project
configuration. It refuses as a snapshot mismatch before any step, after the rearm has consumed the intent row and left
the lease unbound at the new epoch; the `up` over the recorded configuration then succeeds, and the `destroy` after it
settles the run at version 3 with the lease closed and no mode left, as any destroy that no `down` preceded does.
"project up refuses while a Destroy Pending intent is retained, leaving the store unchanged" keeps the in-flight refusal.

`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs` corroborates through separate root processes. "public down then
destroy preserves the recursive source across separate root processes" continues with `up`, `down`, `up`, `down`,
`destroy` and one more reverse pass per `down` and `destroy`. "a root provider is recorded released by destroy and recorded
again by the next up" continues with `up`, `down`, `up`, `destroy`, the provider record owned after the `down` and after
the rebinding `up` and released after the `destroy`. "a destroy after down finds its cluster and registry records already
released" ends by running `up`, `down`, `up`, `destroy` in an environment of its own, the registry record owned at a later
generation after the rebinding `up` and released after the `destroy`. These are steps appended to existing cases, not new
cases: `core/hostbootstrap-core/test/CoverageManifest.hs` declares that family's size and is an input of Phase 2's
evidence, so a new case would have expired it.

`documents/architecture/durable_state.md` and `documents/architecture/lifecycle_state_model.md` state the rebinding, and
`quality/test-support/DocValidatorSpec.hs`: "governed documentation conforms to the standard" passes with them.
`documents/operations/demo_runbook.md` recovers a failed `up` with `project down` or `project destroy` and then a fresh
`project up`, the sequence the failed-`up` case above runs, and its "Down and Destroy" section says nothing about `up`
after `down`, so the runbook needs no edit.

Red first, on the production code before the change, with the process scenarios still separate cases: "a fresh Up rebinds
the bound lease a terminal Down retained" failed with `ModeLeaseNotBindable "production" "bound"`; "project up after
project down rebinds the retained run and a later destroy still settles it" failed at its second `up` with "project
snapshot: SnapshotVerificationError ModeReverseRootInProgress"; the three process scenarios failed with the same refusal;
the two refusal cases, the Open-run case and the Destroy Pending case passed before and after. Six mutants were each
applied alone to the scratch copy, rebuilt, run against the final cases and restored byte for byte. The run set was the
eleven cases above, the Open-run case, the frozen and migrated fresh-Up cases and the Destroy Pending case, 15 in all.
Making the new admission arm always refuse failed 7 of them: the kernel rebind case, the three CLI cases that run `up`
after `down` and the three process cases, while the other eight kept passing. Dropping the classifier alternative in
`Command.hs` failed 6: the three CLI cases and the three process cases with the message above, while the five kernel cases
passed. Admitting every bound lease failed 3: both refusal cases and the Open-run case. Comparing only the recorded lease
version failed "the lease at the recorded version holds other bytes" alone, and comparing only the recorded lease bytes
failed "the retained lease moved to another version" alone. Dropping the verb guard of the new admission arm, which lets
Down and Destroy rearm the retained lease, failed "Down refuses the retained lease without changing any record" and
"Destroy refuses the retained lease without changing any record" and no other case of the whole `LifecycleSpec` and
`AuthoritySpec` groups or of the four `CLISpec` cases above.

`core/hostbootstrap-core/test/ProjectPlanSpec.hs`: "reverse-root substrate is nominal, canonical, Down/Destroy-only, and
sealed" reports the counts its pins hold, 8 for `ReverseRootDownTerminal`, 15 for `decodeReverseRootIntent` and 13 for
`reverseRootIntentKey`; "Production commands admit exactly one fresh or recovered plan identity" passes. The whole
`hostbootstrap-core-test` suite under `-Werror` passed 6129 of 6129 cases in 3879 seconds on a shared host, including the
conditional-family completion check at 45 row completions for the process fixture family; that run preceded the two verb
cases and the failed-`up` case above. One selection of `hostbootstrap-core-test` over the final sources passed 1285 of
1285 cases in 352 seconds: the whole `LifecycleSpec`, `AuthoritySpec`, `CLISpec`, `TeardownSpec`, `HandoffSpec`,
`PortabilitySpec`, `SpecIndexSpec` and `ProjectPlanSpec` groups, the coverage manifest without its whole-suite completion
check, and the four process cases of `RecursiveLifecycleSpec` that run `up`, `down` and failed-`up` cleanup.
`cabal test hostbootstrap-demo-test` from `demo/` passed 350 of 350, and `cabal build` under `-Werror` passed in `core/`
(all targets) and `demo/`. Each Done phase's declared evidence digest, phases 1 to 18 and 21, matches its recorded value.
The Python code check (`ruff`, `black`, `mypy`) passed under the repository's virtual environment and no Python file
changed. No virtual machine, provider or live guest was used.

Final gate. On 2026-12-16 the unfiltered `cabal test all` from `core/` in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0, soft open-file limit 1,048,576) passed all 6323 cases in 5,021.94 seconds over the final sources, every case above among them, and the focused `CLISpec` group passed 168 cases in 100.98 seconds there. That run is a whole-suite gate over compiled fixtures and drives no live `up`; the live observation stays with the sprint named below.

#### Remaining Work

None.

The live observation of `up`, `down`, `up`, `down`, `destroy` is owed by
[Sprint 24.101](#sprint-24101-the-demos-docker-install-and-image-build-use-the-managed-daemon-done).

Three bounded limits stand and are not fixed here.

A crash after the rebinding `up` acquired the Production mode and before it deleted the intent row leaves the mode at the
new epoch beside the old intent row, so a `destroy` before the retried `up` refuses with `ModeEvidenceMismatch`, and the
retried `up` clears it. A crash after the rearm deleted the intent row and before it wrote the unbound lease leaves the
mode and the broker counter at the new generation beside the old bound lease and no row; `up` then refuses with
`ModeEpochMismatch` and `destroy` refuses with a broker generation mismatch, each leaving the store unchanged, so neither
recovers it. The rearm of a closed lease after a `destroy` has the same window. No case drives either crash.

A rebinding `up` refused after the rearm has deleted the intent row cannot be followed by the `destroy` that would have
continued the earlier `down`; a successful `up` over the recorded configuration and then a `destroy` settle the run, which
"project up after a refused rearm leaves a store the next up and destroy settle" asserts.

The process fixture seeds the retained cluster's ownership record by hand and never recreates it, so a sequence with a
`destroy` before the rebinding `up` and a second seeding of that record is not asserted. A longer run of that shape in
one environment failed at its final `destroy` with "release retained cluster: the cluster ownership record is absent",
two probes failed at the second seeding with `NodeVanished` before any rebind, and the cause was not traced further.

### Sprint 24.111: A reverse child reports a refusal made before its effect [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/reverse-executor/HostBootstrap/Teardown/Executor/Internal.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Production modules**: `HostBootstrap.Teardown.Executor.Internal` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

A reverse child that refuses a node in its render pre-flight reports the refusal as an observed failure and runs no effect
([the rationale](rationale.md#a-reverse-child-reports-a-refusal-made-before-its-effect)). The root settles the operation
it journaled, the node stays outstanding and its parent blocked, and the next verb offers the node again. The child
raises the refusal only when no failure row can carry it.

#### Deliverables

- `runStorelessReversePreparedKernel` reports a refusal its render pre-flight makes before the effect as an observed
  failure and runs no effect. It raises the refusal only when no failure row can carry it.
- The lifecycle state document and the rationale state that a child refusing before its effect reports the refusal, and
  that a child which stops without reporting leaves the operation unknown.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS (Linux 7.0.0-44-generic) with GHC 9.12.4 and
Cabal 3.16.1.0, offline and under `-Werror`. The primary cases are in-process and call the executor directly, so the
refusal is provoked by a wrapper of the test's own. The fixture-process case corroborates them over real root, VM and
container processes.

`core/hostbootstrap-core/test/TeardownSpec.hs`: "a reverse pre-flight refusal is reported as an observed failure without
running its effect" opens the worked-demo-shaped down forest, takes its first outstanding operation and drives
`runStorelessReversePreparedKernel` with a wrapper that refuses a decoded released row with "release predecessor is not
owned". It observes one row for that operation, a failed outcome carrying the executor's refusal text, that operation
still outstanding with that failure recorded and no foreign result, and an effect counter of 0. "a reverse whose failure
row cannot be rendered stays refused by the executor" has the wrapper refuse every row and keeps the executor's
refusal with the counter at 0. "a reverse whose outcomes all render still runs its effect once" observes the released row
and a counter of 1.

`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`: "a released prerequisite refuses the next grant and failed-Up
cleanup refuses the foreign release" gained assertions. After the refused cleanup the root's store holds no `op.` row at
`EffectOutcomeUnknown`, and the cleanup node `core.deploy-kind` is recorded at `StepObservedTerminal`. A `destroy` then
exits 0, leaves no unknown row and records that node as released. It is a step appended to an existing case, not a new
case: `core/hostbootstrap-core/test/CoverageManifest.hs` declares that family's size and is an input of Phase 2's
evidence, so a new case would have expired it.

One existing assertion of that case changed. It read `attempts @?= []`, on the understanding that cleanup refused before
reversing anything, because the refused node used to end the child. The refused node is now a failed node, which blocks
its parent and leaves its unrelated siblings schedulable, so the sibling `container` is reversed and the assertion reads
`["container"]`. The foreign-released record is still left as written, and the diagnostic assertions are unchanged.

Red first, on the production code before the change. "a reverse pre-flight refusal is reported as an observed failure
without running its effect" failed with the refusal raised ("teardown: reverse descent refused: release predecessor is not
owned") where a reported failure was expected. The other two cases passed, as the guards they are. The fixture case with
only the unknown-row scan added failed on exactly one row, the operation of `core.deploy-kind`, so the fixture does reach
the pre-flight and discriminates.

Six mutants were each applied alone to the scratch copy, rebuilt, run against these cases and restored byte for byte.
Raising the refusal again failed the first case with the message above and the fixture case at `attempts`, which read `[]`
as it did before the change. Reporting a refused outcome instead of a failed one failed the first case on the reported row
and the fixture case at the assertion that failed-Up cleanup ran, because the refused node then settles, the unwind
completes and no cleanup failure is reported. Running the effect before the pre-flight failed the first two cases on
their effect counters and passed the fixture case, whose cluster node is core-managed and leaves no attempt to count.
Dropping the guard on the failed row failed the second case alone. Refusing every template failed all four cases.
Reporting the failure without the refusal's text failed the first case and the fixture case, which shows that the text
reaches the root's diagnostic through the settlement.

The existing cases that must not move stayed green: "an interrupted reverse child leaves its operation unknown", "an
interrupted root reverse refuses to repeat its unknown effect", "a routed cluster cleanup releases its root lease after
backend refusal", "a failed reverse operation is settled once and terminates the child", "a completed legacy child failure
permits one separately addressed retry" and the three refusals of "the storeless reverse executor refuses mismatched
Prepared and Descend responses without running work". In `core/hostbootstrap-core/test/HandoffSpec.hs`, "the reverse
lifecycle child is storeless and exact" holds the executor's export list, import allow-list, fragment order and 400-line
bound over the changed module, and `core/hostbootstrap-core/test/ProjectPlanSpec.hs` holds "exactly one private module
renders the canonical reverse adapter". No pin needed an edit.

`cabal build --offline all --enable-tests` from `core/` and `cabal build --offline all` from `demo/` pass under `-Werror`.
The whole `hostbootstrap-core-test` suite passed 6132 of 6132 cases in 3322 seconds on a shared host, including the
conditional-family completion check at 45 row completions for the process fixture family; that run preceded the three
cases `LifecycleSpec` and `CLISpec` gained for Sprint 24.110. One selection of `hostbootstrap-core-test` over the final
sources passed 1285 of 1285 cases in 352 seconds: the whole `TeardownSpec`, `HandoffSpec`, `PortabilitySpec`,
`SpecIndexSpec`, `ProjectPlanSpec`, `LifecycleSpec`, `AuthoritySpec` and `CLISpec` groups, the coverage manifest without
its whole-suite completion check, and the four process cases of `RecursiveLifecycleSpec` that run `up`, `down` and
failed-`up` cleanup, among them "a released prerequisite refuses the next grant and failed-Up cleanup refuses the foreign
release". `cabal test hostbootstrap-demo-test` from `demo/` passed 350 of 350. The documentation validator passed, and so
did `quality/test-support/DocValidatorSpec.hs`: "governed documentation conforms to the standard". Each Done phase's
declared evidence digest, phases 1 to 18 and 21, matches its recorded value. No Python file changed, and no virtual
machine, provider or live guest was used.

Final gate. On 2026-12-16 the unfiltered `cabal test all` from `core/` in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0, soft open-file limit 1,048,576) passed all 6323 cases in 5,021.94 seconds over the final sources, among them the 116 cases of `TeardownSpec` and every case above. That run drives no live `up`; the live confirmation stays with the sprint named below.

#### Remaining Work

None.

The live confirmation was made with
[Sprint 24.101](#sprint-24101-the-demos-docker-install-and-image-build-use-the-managed-daemon-done) on 2026-12-17. No
product verb provokes a refusal before the effect on its own, so an edit of the retained VM's owner claim made a
`project up` after a `project down` refuse at the provider node, and the `project down` that followed was refused at the
kind-cluster node because its record already read released. The store then held that node's operation at
`StepObservedTerminal`, its settlement failed with the refusal's text and no operation unknown, and every later
`project down` offered the node again. The real-process fixture above stays the evidence for what the report carries.

Three limits stand and are not fixed here. An operation an older binary left at `EffectOutcomeUnknown` stays there, and
only a reset of the guest recovers it. The demo declares no recovery observer, which is a separate contract with its own
proof of absence. A stranded operation is still reported as "is at unrecognised phase" although its phase is recognised;
rewording that message in `Session.hs` is an optional follow-up.

### Sprint 24.112: The command module's plan chains, deployment actions and host accelerator daemon [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: no new named contract; at most 400 added production Haskell code lines (blank and comment lines not counted).
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Hold the first half of the demo's command module to the structural policy. It covers two regions: the cluster region, from the
declared plan chains through the Kind, object-store and registry actions to the image push, and the service region, from the
blob route through the chart deployment and the service exposure to the host accelerator daemon's start and stop. What
the module does is unchanged.

#### Deliverables

- The 64 Hard measurements of the cluster region (15 bindings) and the 62 of the service region (20 bindings) are removed.
  A long step list is a list of named steps, and an over-deep expression, an over-long expression and a callback over the
  limit are each a named step of their own.
- Nothing else changes. The module's export list and every message it renders are those of the checkout before, and the
  demo suite's test inventory is unchanged.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`. Each region was corrected in a scratch mirror of the checkout of its own that differed from it in this one
file, and the numbers below are those mirrors'. The assembled candidate is measured in
[Sprint 24.118](#sprint-24118-the-demos-one-readability-roster-done).

The readability tool measured 64 Hard measurements in the cluster region and 62 in the service region before, and none after.
`cabal test hostbootstrap-demo-test` from `demo/` passed 405 of 405 in each mirror, the test inventory identical to the
checkout's, and fourmolu in check mode and hlint reported nothing on the file. The cluster region added 200 production Haskell
code lines and removed 103, and the service region added 178 and removed 109: 378 added against the cap of 400. The cluster
region's string literals are, as a multiset, those of the checkout's file. The two outputs merged with a three-way merge over the
checkout's file without a conflict. An independent verification pass over each mirror re-measured the tool, re-ran the suite,
compared the inventory and read every hunk of the diff, and found no blocker or major defect. Its minor notes were the
three imports added inside existing import lists and the stage helpers that are still let-bound inside the cluster
deployment's callbacks.

The command suite holds the textual order of several declarations of this module, and the service region's first full run
failed three of its cases until the order of the chart deployment's stages, of the activation installation inside its
codec callback and of the host exposure helper's stages was restored, so those orders are load-bearing for the suite.

Boundary: no unit test drives the launch of the host accelerator daemon and its cleanup on failure, which this sprint
restructured (the start under a mask, the detached child and the abort of a tracked or an untracked launch). Its equivalence
rests on a reading of every hunk by the implementer and by the verification pass, who found the order of effects, the
masking, the cleanup order, the messages and the argument order unchanged. Its live run belongs to the acceptance phases
that declare a host accelerator: [Phase 26](phase-26-apple-silicon-substrate.md) and
[Phase 28](phase-28-windows-and-wsl2-substrate.md).

#### Remaining Work

None.

### Sprint 24.113: A retained VM, its share and its guest alias report one generation for every incarnation [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Sprint budget**: one call-site adoption; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

The `project up` after a `project down` finds the VM the down retained under the generation its owner claim carries and
starts it again. The demo observes its provider, its durable share and its guest alias at one stable generation instead of
the prepared gate's fence, which rotates between lifecycle commands
([the rationale](rationale.md#a-recreated-resource-reacquires-its-released-record-at-its-stable-generation) already holds
that a provider, its share and its guest alias report one generation for every incarnation).

#### Deliverables

- The exact VM provider, the exact VM share, the guest alias and the Direct provider observe one named generation, and the
  demo's command module reads the gate's fence nowhere.
- A case of the demo's command suite names the four observation sites and the absence of the fence.

#### Validation

The failure it corrects is the first live `up` after a `down`, recorded in Sprint 24.101's Validation.

`demo/test/CommandsSpec.hs`, case "a provider, its share and its guest alias report one generation for every incarnation":
the exact VM provider, the exact VM share and the Direct provider each observe their resource once at the named
generation, the guest alias reports the same one, and the command module reads the gate's fence nowhere. The demo suite
ran 406 tests, the 405 before it and this case, and all passed under `-Werror` in 31.57 seconds on the candidate, built
cold in a scratch mirror of the checkout that differed from it in the two Implementation files only. Fourmolu in check
mode and hlint report nothing on both files. With the gate's fence restored at one of the two provider sites of that
mirror, the case alone fails with “every provider-family observation names the one stable generation”.

The two Implementation files are those of the landed checkout. The correction stands in `HostBootstrapDemo.Commands` beside the
structural work of Sprints 24.112 and 24.114, and the case stands in `demo/test/CommandsSpec.hs` beside the structural work of Sprint
24.116. `cabal test hostbootstrap-demo-test` from `demo/` over the checkout passed 406 of 406 in 18.86 seconds of test time under
`-Werror`, among them that case.

#### Remaining Work

None.

The live observation of `up`, `down`, `up`, `down`, `destroy` over the correction belongs to
[Sprint 24.101](#sprint-24101-the-demos-docker-install-and-image-build-use-the-managed-daemon-done), which owns the live
observation of the first `up` after a `down`.

### Sprint 24.114: The command module's probes, provisioning and reverse children, and the configuration and server summaries [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/src/HostBootstrapDemo/Config.hs`,
`demo/src/HostBootstrapDemo/Web/Server.hs`
**Production modules**: `HostBootstrapDemo.Commands`, `HostBootstrapDemo.Config`, `HostBootstrapDemo.Web.Server` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 added production Haskell code lines (blank and comment lines not counted).
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Hold the second half of the demo's command module, and the two other modules whose bindings carry the policy's Hard
limits, to the structural policy. The command module's second half covers the harness probes and verdicts and the waits on
a provider (the probe region) and the exact VM and Direct providers, the image build and the reverse children (the
provisioning region). What the three modules do is unchanged.

#### Deliverables

- The 74 Hard measurements of the probe region (33 bindings) and the 51 of the provisioning region (21 bindings; one
  binding, the exact VM share, belongs to both) are removed from the command module, and the 10 of the configuration
  module and the web service module (5 bindings) with them. A rendered text that was one expression is a named piece, and the
  one summary that joined its pieces with an operator joins them with a concatenation of the same pieces in the same order.
- Nothing else changes. The three modules' export lists and every message and rendered summary are those of the checkout
  before, and the demo suite's test inventory is unchanged.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`. Each region was corrected in a scratch mirror of the checkout of its own that differed from it in its own
files only, and the numbers below are those mirrors'. The assembled candidate is measured in
[Sprint 24.118](#sprint-24118-the-demos-one-readability-roster-done).

The readability tool measured 74, 51 and 10 Hard measurements before in the three mirrors, and none after.
`cabal test hostbootstrap-demo-test` from `demo/` passed 405 of 405 in each, the test inventory identical to the checkout's, and
fourmolu in check mode and hlint reported nothing on the changed files. The probe region added 141 production Haskell code
lines and removed 151, the provisioning region added 104 and removed 101, and the configuration and server modules added 24
and removed 18: 269 added over three modules against the cap of 400. The configuration and server summaries were compared
with the checkout's over 3,248 generated inputs and rendered the same text for every one. An independent verification pass over each mirror
found no blocker or major defect in any of the three. Its minor notes were two single call lines of over 200 characters and
one flattening helper applied at two types in the probe region, and, in the provisioning region, a source guard of the command
suite that the refactor had left empty, which [Sprint 24.116](#sprint-24116-the-command-suites-cases-are-named-assertions-done)
retargets.

The provisioning region's step helpers are arranged so that the command suite's slices of the module keep the text they
read: every helper of that region is a local binding, and the one new top-level helper follows a declaration no case slices.

Boundary: the exact VM share's guest-alias branch drops a refusal. The result it receives for the alias still carries
the alias reconcile's own outcome, a refusal included, and the branch continues without reading it, as though the alias were
settled. This sprint preserved that behavior exactly and fixes none of it; the finding is recorded in the phase's
Remaining Work.

#### Remaining Work

None.

### Sprint 24.115: The accelerator daemon, its wire protocol and the container pull [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Accelerator/Daemon.hs`, `demo/src/HostBootstrapDemo/Accelerator/Protocol.hs`,
`demo/src/HostBootstrapDemo/Container.hs`
**Production modules**: `HostBootstrapDemo.Accelerator.Daemon`, `HostBootstrapDemo.Accelerator.Protocol`,
`HostBootstrapDemo.Container` (3; cap 3)
**Sprint budget**: no new named contract; at most 400 added production Haskell code lines (blank and comment lines not counted).
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Hold the accelerator daemon, its CBOR wire protocol and the container pull to the structural policy. What they do, and
what they put on the wire, is unchanged.

#### Deliverables

- The 17 Hard measurements of the three modules (13 bindings) are removed. The worker session's setup, its masked section
  and its restore are separate named helpers that run inside the same masked scope as before, a big-endian word is
  read as two halves of its high half first, and the two refusal texts of the pull are named pieces.
- Nothing else changes. The export lists and imports of the three modules, every message and every byte the protocol writes are
  those of the checkout before, and the demo suite's test inventory is unchanged.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`, in a scratch mirror of the checkout that differed from it in these three files. The assembled candidate is
measured in [Sprint 24.118](#sprint-24118-the-demos-one-readability-roster-done).

The readability tool measured 17 Hard measurements before and none after. `cabal test hostbootstrap-demo-test` from `demo/`
passed 405 of 405, the test inventory identical to the checkout's, and fourmolu in check mode and hlint reported nothing.
The sprint added 86 production Haskell code lines and removed 81 over three modules against the cap of 400. A differential
over 2.5 million inputs found the two big-endian readers returning the same result and the same error text as before,
and seven scenarios of the worker session, with its buffering setup, its restart and its masked section, behaved as before.
An independent verification pass re-measured the tool, re-ran the suite, compared the inventory and read every hunk, and
found no blocker or major defect.

Boundary: the branch that builds the Windows CUDA worker moved without a change of text, and no test on this host
executes it; it is checked for compilation only, and its live run belongs to [Phase 28](phase-28-windows-and-wsl2-substrate.md).
A worker whose buffering setup itself throws was not exercised by the differential.

#### Remaining Work

None.

### Sprint 24.116: The command suite's cases are named assertions [Done]

**Status**: Done
**Implementation**: `demo/test/CommandsSpec.hs`
**Production modules**: none (0; cap 3)
**Sprint budget**: no new named contract and no production change.
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Hold the demo's command suite to the structural policy without changing which cases it runs, what any case asserts, or
the text a case reports when it fails, and keep every one of its source-text guards over the command module as strong as
it was.

#### Deliverables

- The 71 Hard measurements of the suite (five bindings, chiefly the list of the suite's cases) are removed. Each case body is a
  named assertion beside the list, and each list entry is the case's exact name and the assertion's name; the names, the
  nesting of the groups and the order are unchanged.
- The two source guards over the command module that the refactors of Sprints 24.112 and 24.114 would have left empty
  are retargeted at the text that now holds what they guard, and each is shown to fail when the text it guards is planted.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`. The suite was corrected in a scratch mirror of the checkout of its own, and the numbers of its first two paragraphs are
that mirror's. The assembled candidate is measured in
[Sprint 24.118](#sprint-24118-the-demos-one-readability-roster-done).

The readability tool measured 71 Hard measurements in `demo/test/CommandsSpec.hs` before and none after. `cabal test
hostbootstrap-demo-test` from `demo/` passed 405 of 405, the test inventory identical to the checkout's, and fourmolu in
check mode and hlint reported nothing. The file added 692 code lines and removed 276. An independent verification pass found no blocker or
major defect, and two advisory notes of the tool on assertions whose bodies delegate to several helpers.

The suite reads the command module as text, so a refactor of that module can empty a guard that says a thing is absent. Each guard was
re-measured over the module as the command-module sprints leave it, with the slice of text it reads before and after. Two lost what they
guarded. `demo/test/CommandsSpec.hs`, case "Incus reverse re-enters the retained provider ownership record", read the text of
the provider reverse up to its final alternative, which no longer holds the helpers of the Incus branch, and now reads those helpers
as well and asserts that the retained provider delete is among them. Case "application-facing host clients open only their semantic
resolved exposure" looked for a fixed local endpoint in the body of each adopter, and now reads the helpers the object-store and registry
adopters hand their endpoint work to. Each retargeting was proved by planting the thing it guards in a scratch mirror and running the case alone, and
restoring the file byte for byte (cmp): a raw provider delete plan planted in the reverse child failed the first case with “Incus
reverse still reaches the raw provider delete plan”, a fixed `127.0.0.1:` endpoint planted in the object-store installation
failed the second with “deployObjectStoreAction stepCfg execution constructs a fixed local endpoint”, and the healthy
control passed the three cases it ran, those two and the case of Sprint 24.113.

#### Remaining Work

None.

### Sprint 24.117: The other suites' cases are named assertions [Done]

**Status**: Done
**Implementation**: `demo/test/ClusterConfigSpec.hs`, `demo/test/NestedLayout.hs`, `demo/test/AcceleratorSpec.hs`,
`demo/test/AcceleratorRuntimeSpec.hs`, `demo/test/WebServerSpec.hs`, `demo/test/RootSelectionSpec.hs`,
`demo/test/GovernanceSpec.hs`, `demo/test/PackageSpec.hs`, `demo/test/ConfigSpec.hs`
**Production modules**: none (0; cap 3)
**Sprint budget**: no new named contract and no production change.
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

Hold the demo's other nine test modules to the structural policy without changing which cases they run or what any case asserts.

#### Deliverables

- The 66 Hard measurements of the four cluster-configuration, layout and accelerator modules (16 bindings) and the 51 of the
  five web service, root selection, governance, package and configuration modules (13 bindings) are removed. A case
  body is a named top-level assertion, or a named helper beside the list, and each list entry keeps the case's exact name,
  its group and its order.
- The configuration suite's module gains the extension for ambiguous types, because its decode-rejection rows fix the decoded type
  by type application alone.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`. Each set was corrected in a scratch mirror of the checkout of its own that differed from it in its files only, and the numbers
below are those mirrors'. The assembled candidate is measured in
[Sprint 24.118](#sprint-24118-the-demos-one-readability-roster-done).

The readability tool measured 66 and 51 Hard measurements before in the two mirrors, and none after. `cabal test
hostbootstrap-demo-test` from `demo/` passed 405 of 405 in each, the test inventory identical to the checkout's, and fourmolu in check mode and hlint reported nothing on the
changed files. The first set added 185 lines and removed 99, and the second added 412 and removed 218. The string and numeric
literals are those of the checkout's files, except that the two fake daemons of the web service suite, which each spelled the
same answer, now share one, so four of its string literals occur once instead of twice. The two source guards that read these
files, the guard of `PackageSpec.hs` over the compiler options and the guard of `RootSelectionSpec.hs` over repository-root
lookups and relative literals, passed in the full run. An independent verification pass over each mirror found no blocker or major defect.
Its minor notes were the module-wide extension for ambiguous types in the configuration suite, which core modules and core tests already use, and that a few one-line cases that were not Hard sources were moved into named bindings too, so that every row of a table has one shape.

#### Remaining Work

None.

### Sprint 24.118: The demo's one readability roster [Done]

**Status**: Done
**Implementation**: `demo/quality/scopes/demo-readability.txt`, `demo/test/QualityRouteSpec.hs`,
`demo/documents/engineering/demo_quality.md`, `demo/DEVELOPMENT_PLAN/system-components.md`, `quality/scopes/24.yaml`
**Production modules**: none (0; cap 3)
**Sprint budget**: no new named contract and no production change.
**Substrates**: linux-cpu
**Contracts checked**: [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md).

#### Objective

The demo's structural check reads one roster that names every Haskell input of its two components as a whole file.

#### Deliverables

- `demo/quality/scopes/demo-readability.txt` names the 28 Haskell inputs of the executable and the test suite, one whole file to a
  line.
- A case of the quality route suite holds that the roster names the Haskell inputs of the components, each as a whole file
  and once.
- The demo's quality document, its component inventory and the plan scope file name the one roster.

#### Validation

Every run below was made on 2026-12-16 on native x86_64 Ubuntu 24.04.5 LTS with GHC 9.12.4 and Cabal 3.16.1.0, offline and
under `-Werror`, on the candidate assembled from the five sprints before this one and the correction of Sprint 24.113, built
in a scratch mirror of the checkout that differed from it in the files these sprints name and nothing else.

`demo/test/QualityRouteSpec.hs`, case "the readability roster names the Haskell inputs of the components", holds the roster
whole-file and complete. `cabal test hostbootstrap-demo-test` from `demo/` passed 406 of 406 in 18.77
seconds of test time: the suite of 405 before, the case of Sprint 24.113 and the roster case under its new name, with the
inventory differing from the checkout's in those two lines only. The readability tool over the whole demo without `--sources` exits 0:
28 inputs analyzed, none excluded and none failed, 0 Hard measurements, 1,041 Warning and 25 Advisory (466 Hard measurements in
140 bindings across 16 files were counted before Sprint 24.112). fourmolu in check mode over `app`, `src` and `test` and hlint
over `app` and `src` report nothing.

A comparison of the string and numeric literals of every changed source file with the checkout's found the web service, accelerator
daemon and container modules identical. The command module's differ in 21 strings, which are pieces of messages that are now
shared (a text spelled twice is spelled once, and the other texts of such a message are assembled from the shared piece), and
in one numeric literal, the constant of Sprint 24.113. The configuration module splits one summary line into two pieces, and the
protocol module reads a big-endian word by halves, so six of its numeric literals occur less often.

Through the project binary's check-code verb, run from `demo/` after `project init` on a mirror of the candidate that carries a
read-only copy of the Git metadata, with fourmolu 0.19.0.1 and hlint 3.10 on the path, all five legs ran and the verb exited 0 in
705 seconds: the source audit printed 13 authored inputs for the executable and 27 for the test suite, the formatter and the
linter reported nothing, the structural check read 28 analyzed inputs with no Hard finding, and the warning-clean build with tests
and benchmarks succeeded. A sha256 over every file of `demo/` outside the build directories was identical before and after.

Over the landed checkout itself, on the same desktop and toolchain, offline: `cabal test all` from `demo/` exited 0 between 21:46:28 and
22:47:00 UTC on 2026-12-16, with the demo suite passing 406 of 406 in 31.01 seconds, the core suite 6,323 of 6,323 in 3,502.90 seconds,
the quality package's two suites 1 of 1 and 3 of 3, and the live provider suite, which declines without its confirmation variable,
passing; `cabal test all` from `core/` exited 0 between 22:47:12 and 23:49:24 UTC, its core suite passing 6,323 of 6,323 in
3,520.52 seconds; `poetry run python -m hostbootstrap.check_code` exited 0 and `poetry run python -m hostbootstrap.test_all` passed
463 tests. The readability tool exits 0 over the quality package's sources and over the foundation's owned roster. The lifecycle
sequence of Sprint 24.101 ran over the same checkout in the linux-cpu guest.

Five independent reviews, read-only on the checkout, compared every hunk of the diff from the code before Sprint 24.112 to the
landed code (the command module in four ranges and the five smaller modules) and none found a behaviour difference beyond the
generation constant of Sprint 24.113 and the shared message pieces, which render the same text. Each compared effect order, the
placement of exception handlers and cleanup, the results returned on every failure path, and the message, argument and constant text,
by token and literal comparison and by reading. Differential harnesses compiled the verbatim old and new text against stubs of the
foundation and compared results, effect traces and failures: 2,097,152 scenarios of the exact VM share, 6,968 comparisons over 24
helpers of the command module's middle range, 4,077,172 comparisons of the protocol module's readers (with the arithmetic also
worked through for every word width), 49 scenarios of the accelerator daemon, each run as a process on both sides, and 380,437 checks
over the container and web-server extracts. Mutants planted in the harnesses were caught, except one regression of the accelerator
daemon (a cleanup skipped when a buffering call throws) that no input provokes on a fresh pipe, whose block was compared statement by
statement instead. The stubs fix the foundation's answers, the
host accelerator daemon's launch and cleanup was compared by reading, by its literal text and by its effect order only, the Windows
CUDA worker builder ran only as recorded arguments, and no Windows host ran the Windows branches.

The declared gate over the landed checkout: on the linux-cpu guest (x86_64 Ubuntu 24.04.5 with nested KVM and Incus, 10 CPU, 23 GiB of
memory, 214 GiB of disk with 193 GiB free before and after), from a reset demo state and a mirror of the checkout made after this sprint
landed, `hostbootstrap run --project-root demo test init` exited 0 in 4 seconds and `test run --gate worked-demo all` exited 0 between
00:27:15 and 06:09:55 UTC on 2026-12-17 (5 h 42 min), reporting “test report: 10/10 passed” and “gate worked-demo passed all 10 expected
rows”: pristine-bootstrap, web-build, e2e-tabs, registry-persistence and durable-readback each passed under the variants hello-world
(run run-4d1369b757c4) and hello-universe (run run-573794a4d243). The browser journeys printed their receipts for chromium, firefox and
webkit under each variant (accelerator-add with 5 hits and budget-content, overview-content, status-content and tabs-navigation with 3
each) beside the request receipts (accelerator-refusal, budget-api, bundle-served, marker-lifecycle, marker-method-refusal and
unknown-route). Afterwards the guest held no virtual machine, container or Kind cluster, the 12 resource records the two runs left were
`released` except the two daemon records, `owned`, and 193 GiB of disk was free.

#### Remaining Work

None.

### Sprint 24.119: Share readiness consumes the settled guest alias [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Production modules**: `HostBootstrapDemo.Commands` (1; cap 3)
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/ownership_invariant.md`

#### Objective

The copy-source step publishes share readiness only after the admitted guest alias settles.

#### Deliverables

Propagate the alias refusal before carrying or registering share readiness.

#### Validation

On 2026-12-20, the exact `CommandsSpec.hs` cases for copy-source adoption and Incus retained reverse
both passed from `demo/` in 0.62 seconds on native x86_64 Ubuntu 24.04.5. An isolated source control that
discarded the inner alias result failed the copy-source guard with “only a settled alias can carry and
register share readiness”. The checkout kept the healthy source. Sprint 24.108 owns the live observation.

#### Remaining Work

None.

### Sprint 24.120a: Abandoned Harness recovery verifies the acquired prefix [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Mode`, `HostBootstrap.Lifecycle.ResourceRecord`,
`HostBootstrap.Lifecycle.Session` (3; cap 3)
**Sprint budget**: one abandoned Harness resource admission and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

The abandoned Harness sweep uses each resource's verified root or child plan journal to establish which
canonical members can be absent. A journaled resource still requires its exact protected record.

#### Deliverables

The sweep admits absent members that have no journaled operation in the owning plan and rejects
unrecognized members and missing records for journaled operations.

#### Validation

`HarnessSpec.hs` exercises “abandoned Harness recovery requires records for journaled resources only”
with an owned provider record and a missing cluster record. The sweep admits a successor after the
provider release when the cluster has no journaled operation and refuses the same missing record after
a committed cluster call.

On 2026-12-20, native x86_64 Ubuntu 24.04.5 passed the abandoned-prefix case and per-release
checkpoint case in 1.06 seconds. The strict complete-membership and sealed export controls passed
all four cases in 0.96 seconds. The test fixture observed one exact owned release and successful
successor admission after the never-journaled omission. A journaled missing member caused refusal
before invoking the release callback. Fourmolu and HLint passed for the changed core production files.

#### Remaining Work

None.

### Sprint 24.120: An interrupted Harness setup can close its owned prefix [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

The Harness unwinds a failed bring-up through the resources and frame entries that actually acquired ownership.
The same case can start again through the public command.

#### Deliverables

The interrupted prefix has an exact release inventory and a terminal Harness disposition.

#### Validation

On 2026-12-12 the Linux CPU demo's partial bring-up left reverse work outstanding at a guest that
had never built its binary or image. The next test command refused the incomplete resource-record set.
Qualify a focused failed-setup case through the public test route and observe that retry can start
after routine reverse cleanup.

On 2026-12-20, the dedicated x86_64 Ubuntu CPU guest received a mirror of the 1,592 authored checkout
paths. After subtracting the isolated bootstrap refusal, both sides measured the source projection
`4cd567dfed44709a565dec1175995bea7a98a8dfb5e9d417b3490849ff35e56f`. The control refuses after
provider settlement and before the guest binary build. The repository Python bootstrapper started the
cold build for `test init` in that workspace. The build and `test init` exited 0.

The same day's native x86_64 Linux `RecursiveLifecycleSpec` run passed both selected cases in 11.08 seconds.
The next Harness run released an externally killed run child-first and admitted both successor variants.
When the fixture exposed a foreign cluster node, recovery preserved the retained provider and bound lease
and reported the cluster refusal.

The first isolated `poetry run hostbootstrap run --project-root demo test run pristine-bootstrap --variant hello-world`
exited 1 at the injected bootstrap refusal. Its normal Destroy lacked the unbuilt guest executable and
reported incomplete reverse work. The protected `run-4e3ca9de2dc8` lease remained Bound, with one owned
`core:deploy-vm` record at generation 1. The root journal held committed `core:ensure-vm-provider` and
`core:deploy-vm` operations and a terminal `core:build-pb` refusal, with no cluster or registry operation.
Incus showed the run's VM and the pre-existing stopped fixture. Docker listed no containers on the outer guest.
The case reported a Production-state tripwire alongside the failed teardown. The second invocation refused
the same run's sweep on resource-record membership. The `core:build-pb` journal row recorded a terminal
refusal without an acquisition. The next candidate admits omissions proved by that terminal disposition and
still requires records for committed or unresolved operations. That retry passed membership and then refused
the retained provider's step-declared release adapter. Sprint 19.22 qualifies the adapter correction using
the original protected state.

With the adapter correction the fourth invocation released the original provider at generation 1 and
closed `run-4e3ca9de2dc8`. The same `hello-world` row acquired a new lease, `run-4ec673b08684`, with
a new data root. The original generated config and data root were reclaimed in routine sweep.
The fourth invocation hit the same injected failure, with the replacement VM and lease retained.
For cleanup, one more public run used a temporary operator test budget of 60 cores against the guest's
10 cores. The sweep closed the replacement lease and released its provider before the budget refused
the new acquisition. All three leases were Closed, both provider records were Released, the Harness mode
and generated config were absent, and `.test_data` was empty. Incus listed only the unrelated stopped
fixture, and the outer guest's Docker listed no containers. The original operator budget was restored.

#### Remaining Work

None.

### Sprint 24.121: Production reverse settles after a refused new up [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

After a terminal Down and a refused new Up, another Down reaches a durable terminal outcome and admits
Destroy without operator intervention.

#### Deliverables

Reverse admission and release use the current attempt's proved acquisitions and retained predecessors.

#### Validation

On 2026-12-16 and 2026-12-17 on Linux CPU, a refused repeated Up followed by Down left a reverse
intent that prevented Destroy. A Down with no preceding failed Up returned success and wrote nothing.
Qualify the refused-Up sequence and the already-Down control in the public lifecycle fixture and observe
the Incus lifecycle through the final live campaign.

On 2026-12-20 on native x86_64 Linux, both existing rearm and Down-to-Destroy controls passed in 27.92 seconds.
The new public recursive case reproduced the open failure in 12.98 seconds. A second Down immediately after
terminal Down kept the protected image byte-identical. After a refused renewed Up at the root, the cluster and
registry records were still released. Down entered the child and exited 1 with `release predecessor is not owned`.
The first candidate still refused. The fixture's protected journal showed a terminal forward root refusal
and a separate successful failed-Up unwind for that same root operation. The revised proof checks those
paired outcomes and still requires the archived resource image and absence of child attempts.

The final native x86_64 Linux fixture passed with five companion recovery and lifecycle cases, six in
76.67 seconds. Down after the refused renewed Up made no child crossing, preserved both released resource
records and the cluster tool's mutation history, and reached a terminal receipt. Repeating Down kept the
entire protected image byte-identical. Destroy exited 0 and closed Production mode. The final Incus
Production lifecycle remains part of Sprint 24.108.

#### Remaining Work

None.

### Sprint 24.122: Accelerator daemon startup preserves causes and cancellation [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`,
`documents/engineering/accelerator_daemon.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/architecture/ownership_invariant.md`

#### Objective

Daemon startup reports the failure at its owning boundary. Failed cleanup retains both the original
readiness cause and the cleanup cause, and cancellation propagates.

#### Deliverables

Report protected-entry failures, launch failures, readiness failures and termination failures with their
own diagnostics. Exercise message construction with distinct readiness and cleanup text.

#### Validation

2026-12-20, native Linux x86_64, GHC 9.12.4 and Cabal 3.16.1.0. The focused `CommandsSpec` selection
passed all three cases in 0.13 seconds. The protected-store guard held the operation entry and the
body error boundary, the startup case observed the readiness cause, child output and cleanup cause
in acquisition order and verified that `UserInterrupt` survives cleanup, and the Windows launch
fixture checked its hidden launch and PID write. The untracked cleanup assertion also retained a
distinct termination error. The source formatter and linter passed and the structural check found zero
Hard measurements over 28 demo inputs. Native daemon restart runs belong to the acceptance phases
that declare those hosts.

#### Remaining Work

None.

### Sprint 24.123: Registry bucket credentials stay inside the command scope [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/ownership_invariant.md`

#### Objective

The registry-bucket command owns the environment change and its restoration within one exception-safe scope.

#### Deliverables

Credential setup, use and cleanup occur under the same bracket.

#### Validation

2026-12-20, native Linux x86_64, GHC 9.12.4 and Cabal 3.16.1.0. The focused `CommandsSpec` case passed
in 0.03 seconds. It observed the temporary alias inside the command, removal after normal return when
there was no previous value, and restoration of the previous alias after another thread interrupted the
running command with `UserInterrupt`. The demo linter and structural check passed, with zero Hard
measurements across 28 inputs.

#### Remaining Work

None.

### Sprint 24.124: Readiness failures retain the provider and Docker diagnostics [Done]

**Status**: Done
**Implementation**: `demo/src/HostBootstrapDemo/Commands.hs`, `demo/test/CommandsSpec.hs`, `quality/scopes/24.yaml`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

The provider and Docker waiters report the failing readiness observation with its original detail.

#### Deliverables

Carry the bounded poll failure into the structured lifecycle refusal for both waiters.

#### Validation

2026-12-20, native Linux x86_64, GHC 9.12.4 and Cabal 3.16.1.0. The two focused `CommandsSpec`
cases passed in 0.10 seconds. The waiters' structured refusal carried the Incus command exit code,
guest-agent stderr and provider stdout for one fixture, and the Docker socket diagnostic for the
other. The existing cluster service probe continued to distinguish a terminal launch failure from a
retryable connection refusal. Fourmolu, HLint, and the 28-input structural check passed.

#### Remaining Work

None.


### Sprint 24.125: Re-run the declared gate after the strict test reads and the interpreter guard [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The documentation reconciliation phase edits the core and demo test sources it covers: it adds the
interpreter-token guard and replaces every lazy file read in the core and demo test sources with a strict
read. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its
`**Evidence covers**` paths no longer matches. Nothing in this phase's behavior changes. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

On 2026-12-21 and 2026-12-22 the declared gate ran unchanged on the final candidate, whose covers digest measured
`7ba10d6ef579a81f84929fa7ea3e89b87017b56ca38fd43005046f2faa6f00e1` before the runs and after them. The Linux CPU guest's
checkout matched the host tree across all 1,593 authored paths before the live run began.

The host static gate (§ JJ) ran in the guest at its default soft open-file limit of 1,024, which the runs recorded and never
raised: `poetry run python -m hostbootstrap.check_code` passed, `poetry run python -m hostbootstrap.test_all` passed 463 tests,
`cabal test all` from `core/` passed 6,344 of 6,344 in 3,991.91 seconds, and `cabal test all` from `demo/` passed the 407 demo
cases in 60.31 seconds and the same 6,344 core cases in 3,881.11 seconds. On the desktop, `cabal build all` from `demo/`
passed with warnings as errors and `cabal test hostbootstrap-demo-test` from `demo/` passed 407 of 407 in 26.53 seconds;
Fourmolu 0.19.0.1 passed over the complete demo selection, HLint 3.10 reported no hints over the demo application and source
trees, and the structural readability scan over the demo roster exited 0 with no failed coverage.

On the guest on 2026-12-22 the public bootstrapper ran the Production sequence: `project init` passed in 2 minutes 37
seconds, `project up` in 2 hours 3 minutes 18 seconds, `project down` in 25 seconds and `project destroy` in 51 seconds, and
`test init` replaced the operator test configuration in 4 seconds. The public `test run --gate worked-demo all` admitted the
declared selection of ten rows, generated the run configurations `run-d9726f0779be` for `hello-world` and `run-e68f03aa0342`
for `hello-universe`, and reported 10 of 10 passed with the full-run verdict that it passed all 10 expected rows, after 7
hours 32 minutes 44 seconds. Every row passed: pristine-bootstrap, web-build, e2e-tabs, registry-persistence and
durable-readback, in each variant. The browser journeys printed 48 receipts, all under the one deployment
`072ade02960dfd81f5385717e58fee0f636f71e5b229be4bc60ab602940e9b19`.

After the report the guest listed no demo VM, no Docker container and no Kind cluster, the harness's test-data directory was
empty, and the build directory held only the operator's test configuration, the generated Production configuration having been
removed before `test init`.

#### Remaining Work

None.


### Sprint 24.126: Re-run the declared gate after the NVIDIA acceptance fixes [Active]

**Status**: Active
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The NVIDIA acceptance phase's first live runs on this tree found two defects, and the fixes edit paths this phase's `**Evidence covers**` names: the demo's assertions read a durable file with a local `cat` that the interpreter refuses in the outer host's own frame, and the core's retained-cluster release resolved every cluster as the kind driver, so a Linux GPU cluster was looked up where its records do not live. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its `**Evidence covers**` paths no longer matches. Re-run the phase's declared gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

Run the declared gate unchanged and record the actual results and the measured digest. This sprint has no current-tree run.

#### Remaining Work

- Re-run the declared gate on its machine and record the dated evidence and covers digest before marking the sprint `Done`.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-10-20 ; `MacBookPro`, native arm64 macOS 26.6.2 (build 25G83),
Apple M1 Max, 64 GiB memory, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.3.2, Python 3.14.3,
live universal `linux-cpu` realized through native VZ/aarch64 Lima 2.1.2 guests ;
`cabal build all` and `cabal test all` from `core/`,
`cabal build all -j1`, `cabal test all`, and
`cabal test hostbootstrap-demo-test --test-show-details=direct --test-options=--hide-successes`
from `demo/`, `poetry run python -m hostbootstrap.check_code` and
`poetry run python -m hostbootstrap.test_all` from the repository root,
plus repository Python-bootstrapper
`poetry run hostbootstrap run --project-root demo project init`,
`poetry run hostbootstrap run --project-root demo project up`,
`poetry run hostbootstrap run --project-root demo project down`,
`poetry run hostbootstrap run --project-root demo project destroy`,
`poetry run hostbootstrap run --project-root demo test init`, and
`poetry run hostbootstrap run --project-root demo test run all`
reporting `10/10 passed`, followed by terminal ownership,
Production-data preservation, ambient-state, and covered-source audits ;
pass ; covers 0b27634921cf2e486ef70fcefcc27943206f30197760b685a60ec81d247f80e7

## Remaining Work

- Sprint 24.126: re-run the declared gate after the NVIDIA acceptance fixes and record its dated evidence and covers digest.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/unrepresentable_state.md` — the surface this phase changes in it.
- `documents/architecture/ownership_invariant.md` — the surface this phase changes in it.
- `documents/architecture/hostbootstrap_core_library.md` — the surface this phase changes in it.
- `documents/architecture/harness_workflow.md` — the surface this phase changes in it.
- `documents/architecture/generic_project_model.md` — the surface this phase changes in it.
- `documents/architecture/binary_context_config.md` — the surface this phase changes in it.

- `documents/architecture/network_reachability.md` — runtime-owned loopback exposure and resolved endpoints.
- `documents/architecture/lifecycle_state_model.md` — the canonical/live dependency registries and fresh
  provider/cluster refinements.
- `documents/architecture/composition_methodology.md` — the exact provider, cluster, workload, reverse, and
  projector composition order.

**Engineering contracts:**
- `documents/engineering/resource_budgeting.md` — the surface this phase changes in it.
- `documents/engineering/derived_project_standards.md` — the surface this phase changes in it.
- `documents/engineering/derived_dockerfile.md` — the surface this phase changes in it.
- `documents/engineering/cluster_lifecycle.md` — the surface this phase changes in it.

- `documents/engineering/testing.md` — what the long gate covers that the static suites cannot.
- `documents/engineering/accelerator_daemon.md` — the per-substrate placement.
- `documents/engineering/build_release.md` — published-base provenance and authenticated derived-image build.

**Cross-references to verify:**

- `documents/operations/demo_runbook.md` — the operator sequence, duration envelope, exact `Unsupported` Direct
  reverse boundary, and disposable-host requirement.
