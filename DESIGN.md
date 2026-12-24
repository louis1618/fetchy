---
name: Fetchy
description: Android media saving, file organization, and browsing
colors:
  primary: "#2454d5"
  background: "#faf9f6"
  surface: "#ffffff"
  field: "#efede8"
  ink: "#181b20"
  action: "#191e23"
  dark-background: "#15171a"
  dark-surface: "#202229"
  dark-field: "#23262d"
rounded:
  thumbnail: "12px"
  field: "14px"
  card: "16px"
  sheet: "26px"
spacing:
  page: "20px"
  grid: "6px"
  folders: "12px"
typography:
  title:
    fontFamily: "Android sans-serif"
    fontSize: "26px"
    fontWeight: 700
    letterSpacing: "-0.6px"
  body:
    fontFamily: "Android sans-serif"
    fontSize: "14px"
    fontWeight: 400
  label:
    fontFamily: "Android sans-serif"
    fontSize: "12px"
    fontWeight: 600
components:
  button-primary:
    backgroundColor: "{colors.action}"
    textColor: "{colors.surface}"
    height: "52px"
    rounded: "{rounded.field}"
  field:
    backgroundColor: "{colors.field}"
    rounded: "{rounded.field}"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.card}"
---

## Overview

**Creative North Star: "Save simply, browse visually."**

Warm neutral surfaces frame real media and recognizable platform marks. The measurements above mirror Flutter logical pixels, independent of screenshot device density.

**Key Characteristics:**

- Neutral surfaces with blue selected states.
- One prominent action per task.
- Flat folder rows and thumbnail-led media browsing.
- Rounded sheets, a subtle grip and grouped action rows.

## Colors

Primary blue identifies active navigation, selections and switches. The dark scheme keeps the same structure with lighter action buttons. Folder color is persistent user metadata; a platform mark retains its own brand colors.

## Typography

Android sans-serif and native Korean fallback follow system scaling. Main titles use the title scale, contextual folder/settings headers use 20 logical pixels, and metadata is secondary. Long filenames truncate in tiles and wrap in details.

## Layout

**The Current Folder Rule.** The floating plus creates a folder under the location currently being browsed; the parent remains editable.

Page content has the shared inset. Media grids have narrow gaps; folder cards have wider gaps. Phone content is capped at 760 logical pixels. Media grid children mount lazily as they enter the viewport. Analysis and share saving actions remain outside the scrollable selection list. Android Back moves up the folder tree or exits the current analysis/detail route.

## Elevation & Depth

Cards are flat. The folder creation button has restrained Material elevation. System modal dimming separates sheets from the current screen.

## Shapes

Thumbnail, field, card and sheet corners use the token scale. Primary buttons share the field radius. The two overlapping blue and pink ovals are also used in the Android launcher mark.

## Components

- Home pairs the URL field with one paste or analyze action. Platform shortcuts and the browser follow, with recent links and active downloads shown when present.
- Files uses underlined tabs for folders, recent saves and favorites. Folder rows and media thumbnails use the same platform marks as Home.
- Details shows a large preview, system actions and measured properties.
- Save uses one selection surface for links, Android sharing and the browser, with formats revealed on demand.
- Settings shows five summary rows with contextual controls and connected accounts one level down.
- Browser keeps the domain visible and presents save choices when a supported post's media is available.

## Do's and Don'ts

- Use actual files, metadata and download state.
- Preserve the reference hierarchy and existing native contracts.
- Keep loading, missing-file and empty states readable.
- Do not fabricate sample counts, media or format availability.
- Do not imitate or replace Android system sharing and permission screens.
