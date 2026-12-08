# iDE Asset Workbench — scope and workflow confirmation

**Purpose:** Decide what the five-section asset workbench (imagine, tweak, customise, edit, prompt) must cover for the latest 34-asset v5 list, and what the design/product stakeholder must approve before the workbench is built.

**From:** the user (iDE brand studio maintainer) · **To:** the design/product stakeholder who owns the iDE brand asset list · **How your answers will be used:** to finalise scope, acceptance criteria, and export rules before implementation starts.

The user has already confirmed that the latest v5 engine list is the needed asset set — this questionnaire does not re-litigate that. It asks the stakeholder for the context only they hold: which assets are canonical, which workflows must be functional, and what constraints are non-negotiable.

## Context

`ide-mobile-studio.html` is being extended with a full asset workbench. The latest v5 engine defines 34 assets — 9 badges, 10 icons, 11 banners, and 4 wallpapers — and the repo also contains older v2/v4 benches, 12 badge alternatives, five connection buttons, four status badges, several lockups, site placeholders, and raster exports. The workbench must let a designer or developer imagine, tweak, customise, edit, and prompt every asset in that list without breaking the existing brand studio or the iOS/brand token system.

## How to answer

About 15 minutes, async. Partial answers are useful; “I don’t know” is more useful than a guess. Flag anything you are unsure of rather than skipping it. Please answer before implementation starts.

## Canonical asset set

### Which of the 34 v5 assets are canonical for App Store submission, and which are marketing or documentation only?

_Why this matters: it determines which assets get first-class export profiles and which can remain experimental._

>

### Are there any assets outside the v5 list that you still consider required — for example a store card, launch asset, or partner badge?

_Why this matters: the user confirmed v5 as the needed set, but the stakeholder may know of a required asset the list omits._

>

## Workflow scope

### Which of the five workflows must be fully functional — imagine, tweak, customise, edit, prompt — and which can ship as guidance or prompt-only?

_Why this matters: it decides whether the build needs a real prompt-to-parameter engine or can ship prompt copy, export rules, and a deterministic parameter mapper._

>

### Which asset-specific customisations and exports are mandatory — for example App Store 1024, OG 1200×630, badge 32 px, wallpaper safe areas, or the iOS icon set?

_Why this matters: these define the customisation presets and export profiles, and they are the difference between a demo and a usable studio._

>

## Constraints and done

### Which brand and platform rules are hard constraints for generated assets — token-only palette, no gradients, 44 pt touch targets, 16 px legibility, OLED true black, or others?

_Why this matters: the workbench should warn or refuse variants that break rules the product cannot ship, not just visually approximate them._

>

### Which assets must remain editable in raw SVG or code, and which should be limited to the parameter UI?

_Why this matters: it defines the Edit workflow and whether custom markup is allowed to replace generated output._

>

### How will you judge the workbench as done — every asset reachable, all five workflows functional, exports correct, no regressions to the existing studio?

_Why this matters: a shared definition of done prevents scope creep and gives the build a testable acceptance bar._

>

## Anything else?

Is there anything we did not ask that the team should know before the workbench is built?