# Demo Design Rationale

**Status**: Non-normative
**Supersedes**: N/A
**Referenced by**: [README.md](README.md), [development_plan_standards.md](development_plan_standards.md)

> **Purpose**: Explain why the demo carries documentation and a plan of its own, including the shapes it
> deliberately does not have, so a later change does not reintroduce one.

This document is **not normative**. The phases say what to build, the standard says how the plan is organized,
and this says why the demo is shaped as it is. It is the one place in this plan that may name a shape the demo
does not use, because naming the rejected alternative is the point. Each entry is written as justification, not
as a chronicle, and names the mechanical check that holds the shape where one exists.

## A consumer that is judged by the release it adopts

The demo is the worked consumer of the foundation, so it is the first project that must adopt the common
documentation release for real. A consumer whose governance is checked only through the checkout around it has
not shown that the release works for a project that stands alone: every link, every profile path and every
status table would be resolved by files the consumer does not own. The demo therefore carries its own documents,
plan and profile, and the checker validates them from the demo's root. The control that holds this is the
relocated copy in the suite, which has nothing around it.

## Two roots and never a walk toward markers

A consumer that carries a documentation tree and a plan tree of its own is the nearest directory that holds
both, so a selection that walks toward those markers answers with the consumer itself the moment the trees
exist. Every read of the foundation then lands inside the demo, where no foundation is. The demo names the
consumer root by the package description that makes it one, and the outer checkout by the foundation package
that makes it one, and gives each its own type so a root of one kind cannot be handed to the path builder of the
other. The guard in `RootSelectionSpec` refuses a demo source that selects a root by documentation markers or hands
a relative literal that climbs out of its package to one of the readers it lists.

## No link leaves the demo root

A link that leaves the demo resolves inside the checkout and fails the moment the demo stands alone. The checker
cannot catch it in place: it compares every segment of a path with the case the directory holds, but a path that
leaves the root is judged by existence alone. The demo's pages therefore never link above their own root, and the
suite shows the blind spot by passing a link that leaves the demo in the nested layout and failing it in a
relocated copy.

## A weaker overlay that is still a valid overlay

The common release refuses an overlay that is unknown, disables a rule or drops a broad category. It accepts an
overlay that merely stops enabling the local rule it once added, because an additive rule is optional by
construction. The demo's own suite therefore states the strengthening itself, and a case fails when the profile no
longer requires a Validation section on the architecture pages or declares a source path the demo does not hold.

## A control pairs a healthy copy with one bad input

A case that only breaks a copy and sees a finding cannot tell the edit from a copy that was already unhealthy. Each
governance control first asserts that the unbroken copy reports nothing, then breaks one input and asserts the exact
finding at the root that carries it, then checks the other root did not move. A text edit refuses to run unless it
finds exactly one place to change, so a control cannot pass for want of an input to break.
