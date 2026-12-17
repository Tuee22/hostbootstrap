# Demo Quality Contract

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](../README.md), [documentation standard](../documentation_standards.md), [demo service](../architecture/demo_service.md), [demo operations](../operations/demo_operations.md)

> **Purpose**: State the contracts the demo's governed documents, package, roots and sources are held to, and how
> its suite builds a control from a healthy input and one controlled bad one.

## The Consumer Quality Contract

The demo is the reference adopter of the common quality release. Two things are held at its own root: a governed
prefix of documents, plan and profile that validates with no demo binary, no service and no build, and an
application gate that builds, checks and tests the package. Each fails alone. A defect in the prefix does not wait
for the application to compile, and a defect in the application does not move the prefix's verdict.

The standalone checker judges the root it is handed, so the demo's directory is judged as a root of its own. A
test that inspects the checkout around the demo selects that checkout explicitly, even when it runs inside the
demo, and never reaches it by a path relative to the demo.

## The Two Roots

The suite runs inside the consumer package, and the consumer sits inside a checkout that holds the foundation.
Inspecting the consumer's own tree and inspecting the foundation's are two questions, and each has its own
selector in `test/RootSelection.hs`:

| Root | Selected by | Selector |
|---|---|---|
| Consumer root | the directory the suite runs in, when it holds `hostbootstrap-demo.cabal` | `selectConsumerRoot`, or `requireConsumerRoot` for the live tree |
| Outer checkout | the consumer's parent directory, when it holds `core/hostbootstrap-core/hostbootstrap-core.cabal` | `selectOuterCheckout`, or `requireOuterCheckout` for the live tree |

Each selector yields a type of its own, with a constructor the module does not export, so a root of one kind cannot
be handed to the path builder of the other: `consumerPath` takes only a consumer root and `outerPath` only an outer
checkout. The types decide which root a path is built below. They do not follow the path into a reader, which takes
any file path. The consumer selector names the directory by what it is, canonical and without a trailing separator
however the path to it was spelled, and never looks above it. The outer selector looks only at the consumer's parent,
for the foundation package and for nothing else. Neither looks at a documentation or plan tree. A refusal names the
directory it examined and the file whose absence refused it.

Selecting a root by walking toward a documentation tree and a plan tree fails in this layout: the demo carries
both, so the walk stops at the demo and every read of the foundation lands where no foundation is. The group "root
selection" holds the selectors over the nested layout and holds each selector to the file it names. It also reads
the export list and the declarations of the selector module, so that neither root type gains an exported
constructor or becomes an alias of the other. One case reads the sources under `app`, `src` and `test` and refuses
a source that names the nearest-marker function, or that hands a relative literal climbing out of the package to
one of the readers it lists: `readFile`, `readFile'`, `doesFileExist`, `doesDirectoryExist`, `listDirectory`,
`getDirectoryContents`, `withFile` and the suite's two source scans. The list is closed, so a read through any
other function is not seen, and a new way to look at the filesystem is added to the list together with a self-test.

## The Package And Its Warning Policy

The warning policy is a property of the package. The `common warnings` stanza of `hostbootstrap-demo.cabal`
carries `-Wall -Wcompat -Wincomplete-record-updates -Wincomplete-uni-patterns -Wredundant-constraints
-Wpartial-fields -Werror`, and the executable and the test suite both import it. A plain `cabal build` therefore
holds exactly the policy the gate holds, with no flag for a caller to remember.

The group "demo package" holds the package's shape as predicates over the Cabal text and the files on disk, each
refused by name when a fixture breaks it. The package declares one executable and one suite and no library. Every
module under `src` is declared by both components, and every module under `test` by the suite. The suite entry
imports each `*Spec` module qualified and runs its `tests`. No flag weakens the policy and no source carries a
compiler-options pragma. The suite is built with the threaded runtime, because its web server cases start Warp.

## Authored Source Roots

The Haskell sources are `app`, `src` and `test`, and the common quality selection in `app/Main.hs` names five roots
for the release `0.1.0.0`: those three, the front end `web/src`, which holds PureScript and one JavaScript entry, and
the browser specs `playwright/tests`. A root that is missing is refused by the shared check before the demo's own
check runs. The overlay `quality/profile.yaml` declares the inventory for the common checker: the corpus `src`,
`app`, `test` and `web/src`, the drift roots `src`, `app` and `test`, the production root `src`, the test root `test`
and the package description `hostbootstrap-demo.cabal`. The chart and the image are deployment inputs, and neither
the selection nor the overlay declares them as source roots.

`hostbootstrap-demo.cabal` declares every other file the image build reads in `extra-source-files`, beside the
Haskell modules of the executable and the suite, and `quality/scopes/demo-components.txt` names those two components.
The group "QualityRouteSpec" holds that inventory against the tree: every file of the web, browser, chart, image, test
and roster directories is declared, no declared input is one the image build's context copy skips, and a package that
drops a declaration, or a component, is reported by name.

## The Check Route

`hostbootstrap-demo check-code` runs one plan of five legs, in this order and each in its own directory, and the first
leg that fails ends the route. The source audit reads the checkout's Git index and prints the manifest of every
authored input it accepts. It refuses a tracked file that a generator owns, generated text outside the bridge's output
root and a required input that has no authored bytes. The image build runs the same route over a copy that carries no
Git metadata, so the build stages that manifest beside the sources and the first leg verifies the copied bytes against
it. The formatter and the linter follow, then the structural check of the readability roster, then the warning-clean build.
Every tool is resolved from the enumerated set before the first leg runs, and a tool that is absent is refused by name.

The roster `quality/scopes/demo-readability.txt` holds every Haskell input of the two components as a whole file, and
each of them carries no hard structural finding. The group "QualityRouteSpec" keeps it complete: each Haskell input is
in it exactly once, and no line names a single binding. The suite starts none of the legs: it runs the
route against a scripted capture to hold that the first leg that exits unsuccessfully or cannot start ends the route and
is named. The structural check is built with a parser the suite does not link, so its controls run through the shipped tools and
are recorded in the plan.

## Governance At The Consumer Root

The governed prefix is `README.md`, `AGENTS.md`, `CLAUDE.md`, `documents/`, `DEVELOPMENT_PLAN/` and
`quality/profile.yaml`. The common release reads it from the demo's root and reports one line for each finding,
naming the rule, the file and the defect. Source-dependent rules, such as the resolution of a named identifier or
of a sprint's cited files, belong to the product conformance run and do not run on the prefix, so every name a page
writes is true by the author's own reading of the tree.

Two properties keep the prefix independent. A page links only to another governed file, so a copy that holds the
prefix and nothing else resolves every link. And the checker cannot compare the case of a path that leaves the root:
it judges such a link by existence alone, so a link that resolves inside the checkout fails the moment the demo
stands alone. The suite holds the second property with a relocated copy, and does not rely on the checker for it.

## Controls

A control pairs a healthy input with one controlled bad one and asserts the exact finding. The group "demo
governance" builds its copies from the live tree with the helpers in `test/NestedLayout.hs`:

- `withGovernedLayout` builds the nested layout, with the demo's governed tree copied into the consumer and into
  a stand-in for the checkout around it, so one input can be broken in one root while the other is watched.
- `withRelocated` copies the governed tree to a fresh directory with nothing beside it.
- `changeOnce` reads a file as strict UTF-8 whatever the locale, replaces the one occurrence of a text and writes
  the bytes back. It fails the case when it finds the text zero times or more than once, so an edit cannot pass for
  want of an input. `truncateBefore`, `appendText` and `writeText` follow the same encoding rules.

Every case that breaks an input first asserts that the unbroken copy reports nothing. The group holds nine such
controls and one case for the edit helpers. The nine controls are:

| Case | Healthy sibling | Bad input | Asserted finding |
|---|---|---|---|
| the live tree passes at the consumer root | none | none | no findings |
| the prefix validates alone beside an unbuildable component | a relocated copy | an unparsable package description and source | no findings |
| a broken demo link fails at the demo owner | the stand-in checkout | one link in the operations page | `docs.relative-link` at the demo, none at the checkout, and the converse |
| the overlay drops the architecture broad category | the stand-in checkout | `broad_categories` emptied | the exact `policy.profile` refusal |
| the overlay carries an unknown key | the stand-in checkout | an added key | a `policy.profile` refusal naming the keys |
| the overlay enables a non-additive rule | the stand-in checkout | a common rule listed as local | a `policy.profile` refusal naming the rule |
| the architecture page loses its Validation section | the stand-in checkout | the section removed | `local.require-validation-section` |
| the overlay keeps its strengthening | the live profile | the local rule dropped from a copy | the weakness the guard reports, and every declared source scope names a path the demo holds |
| a link that leaves the consumer | the nested layout | an outward link added | no findings in place and `docs.relative-link` when relocated |

The tenth case writes a small file of its own and asks `changeOnce` and `truncateBefore` to edit a text that is
absent and one that occurs twice, and `changeOnce` to edit an empty one. Each must fail the case with its own reason,
and the file must be byte for byte as it was. The same file then takes the edit that finds exactly one place.

## Gates

| Gate | Command | Where it runs | Holds |
|---|---|---|---|
| Governance | from the foundation's quality workspace, `cabal run hostbootstrap-quality -- docs --root <demo root>` | an ordinary process of the outer host, with no demo binary, container or cluster | the governed prefix |
| Suite | from the demo directory, `cabal test hostbootstrap-demo-test` | an ordinary process of the outer host | the package, the roots, the governance controls and the unit cases of the service |
| Code check | `hostbootstrap-demo check-code`, run by the image build | inside the derived image build | the source audit or the verification of the staged manifest, the formatter, the linter, the structural check of the owned roster and the warning-clean build of the sources |
| Matrix | `test init` then `test run --gate <gate-id> all`, as [the operations page](../operations/demo_operations.md) spells them | a disposable host with real Docker, a provider and a cluster | the live cases under every declared message variant |

The governance gate and the suite are host gates: the project binary is built host-native on every substrate, so they
run as ordinary processes of the outer host. They prove nothing about a live provider, container or cluster, and
only the matrix exercises those.

The suite runs one case at a time, because its cases open protected stores, bind listeners and read the shared source
tree. A governance fixture builds paths from segments, reads and writes text as UTF-8 bytes and starts no process, so
it assumes no path separator, no locale and no shell.
