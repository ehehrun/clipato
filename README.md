# Clipato

[简体中文](README.zh-CN.md) | **English**

Clipato is a screenshot, image pinning, screen recording, and image organization tool for **macOS 14 and later**. Capture your screen, keep reference images on top of other windows, organize your media, create stitched screenshots and collages, or batch compress, resize, and convert images.

Screenshots, recordings, and media are stored locally. Clipato stays in the menu bar, so you do not need to keep the Console open.

![Clipato Console with sample images](assets/clipato-console.webp)

*Actual Clipato interface with sample images.*

## Features

| Feature | What you can do |
| --- | --- |
| Screenshots and annotations | Capture an area or the current screen; add rectangles, arrows, freehand drawings, text, and mosaic effects |
| Pinned images | Keep images on top of other windows; move and resize them for reference |
| Continuous capture and collages | Capture successive views, stitch long screenshots, or arrange images in grid and freeform collages |
| Screen recording | Record continuous MP4 video, or save keyframes only when the screen changes |
| Vault and collections | Search, filter, sort, preview, and organize images and recordings |
| Image processing | Batch compress, resize, convert, and rename images, or slice a single image into a grid |
| Duplicate and similarity detection | Find duplicate files and images with differences in quality or overlapping content |
| AI collaboration | Install the Clipato Skill for Codex or Claude Code, or connect another compatible client through MCP |

## Contents

- [Quick start](#quick-start)
- [Screenshots and pinned images](#screenshots-and-pinned-images)
- [Continuous capture and collages](#continuous-capture-and-collages)
- [Screen recording](#screen-recording)
- [Vault and collections](#vault-and-collections)
- [Image processing](#image-processing)
- [Exporting and sharing](#exporting-and-sharing)
- [Settings and data management](#settings-and-data-management)
- [AI collaboration](#ai-collaboration)
- [FAQ](#faq)
- [License](#license)

## Quick start

GitHub Releases provide **arm64, x86_64, and Universal** DMGs: choose `arm64` for Apple Silicon (M-series chips), `x86_64` for Intel, or **Universal for either chip**. All require **macOS 14 or later**. Local builds default to Universal and can explicitly target either architecture alone.

Copy the complete `Clipato.app` from the DMG to any local folder to run it; `Applications` is a convenient installation shortcut. After moving the app, reopen it from the new location, reinstall its Skill, and update any existing external MCP or CLI paths.

1. Open `Clipato.app`. Its icon appears in the macOS menu bar; the Console does not open automatically.
2. When you first capture or record the screen, follow the system prompts to grant Screen Recording permission. Quit and reopen Clipato if macOS asks you to do so.
3. Press `F1`, drag to select an area, add annotations if needed, then copy, save, or pin the image. In normal mode, completed screenshots are automatically added to the Vault.
4. Press `F2` to pin your latest image to the desktop.
5. Click the menu bar icon and choose **Console** to browse screenshots, recordings, and collections.

macOS may call the permission page **Screen & System Audio Recording**; this is the system's category name. On macOS 27 or later, full-video recording can optionally include system audio, which is off by default. Screenshots, keyframes, and GIF recordings capture no audio, and Clipato does not request microphone permission.

### Default shortcuts

| Shortcut | Action |
| --- | --- |
| `F1` | Capture Area |
| `F2` | Pin Latest Image |
| `F3` | Start GIF recording; press again to save and copy the GIF |
| `F4` | Start Continuous Area Capture; press again to capture the next image |
| `F5` | Toggle pinned image click-through |

If your Mac uses the function keys for brightness or volume, try holding `Fn` / `🌐`, or assign a different shortcut in Clipato's **Keyboard Shortcuts** settings.

**Start / Stop Area Recording**, **Capture Current Display**, and **Pause / Resume Recording** have no default keys. Assign them in Keyboard Shortcuts. Pause / Resume works with MP4, keyframe, and GIF recording.

Clipato continues running in the menu bar after you close the Console. To quit completely, choose **Quit Clipato** from the menu.

Customize the menu under **System Settings → Menu Bar Menu**. Check the commands you want to show, then drag their handles or use the up/down buttons to reorder them. A full-row placeholder opens at the drop position and neighboring commands move aside, including at either end. Releasing saves the order; cancelling restores it. The editor displays the menu's current titles, shortcuts, checkmarks, and separators. **Console** and **Quit Clipato** remain visible and can be moved. Changes apply immediately and persist after restarting; hiding a command does not disable its keyboard shortcut. Use **Restore Defaults** to restore the original menu.

## Screenshots and pinned images

### Compress a GIF

Right-click one GIF in the Vault or a collection and choose **Compress GIF…**, or open **Image Processing → GIF Compression** to choose an external or saved GIF. Defaults are a 960 px longest edge and a 15 fps target; smaller images and slower animations are not enlarged or given extra frames.

Changing a setting generates an animated preview. Switch between the original and result to compare actual file size, dimensions, frame count, and size reduction. If the file does not shrink, reduce the dimensions or frame rate. **Save Compressed Copy…** saves the exact preview and remembers your last save folder. The original GIF stays intact. Switching pages cancels preview generation and stops playback.

### Capture your screen

1. Move the pointer to the display you want to capture, then press `F1` or choose **Capture Area** from the menu.
2. Before selecting an area, use the pixel magnifier and color value beside the pointer. Press `C` to copy the value or `Tab` to switch between HEX, RGB, and HSL. After copying, continue selecting an area or press `Esc` to exit.
3. Hover over a fully visible window to highlight its border, then click to select the whole window. You can also drag to create a free selection, including when a window is highlighted. Partly covered windows and windows spanning displays use manual selection. Selecting an area hides the color information. After releasing the mouse, drag inside the selection to move it, or drag an edge handle to resize it.
4. Add annotations with the floating toolbar, or finish the screenshot directly.
5. Copy, save, or pin the image. When you are not entering text, press `Enter` or `⌘C` to finish and copy. If an annotation is selected, `Esc` first deselects it; press again to exit the capture.

After selecting an area, use the arrow keys to move it by 1 pt, or hold `Shift` to move by 10 pt. Expand the capture-key reference in Keyboard Shortcuts to see the fixed keys available while selecting or annotating. These keys remain available when global shortcuts are disabled.

Click **Recognize QR Code** in the screenshot toolbar to copy the text from QR codes inside the selection. Multiple results are copied on separate lines. The selection closes after copying succeeds; if no QR code is found, adjust it and try again. Recognition happens on your Mac and does not open links or save a screenshot.

Color values come from the original screenshot pixels in sRGB. HEX is the default; choose HEX, RGB, or HSL under **System Settings → Screenshots & Color Picking → Default Color Format**. Switching with `Tab` applies only to the current screenshot and does not change that default.

The full-screen crosshair is on by default. Turn it off or on under **System Settings → Screenshots & Color Picking → Show Full-Screen Crosshair**.

Choose **Capture Current Screen** to capture the entire display under the pointer and open it for annotation.

Each capture is limited to one display. To capture another display, move the pointer there before starting.

### Add annotations

- **Rectangles, arrows, and freehand drawing**: highlight areas, indicate directions, or draw freely.
- **Text**: click the image to enter text and adjust its color and size. `Enter` adds a line break; `⌘Enter` finishes text entry. You can then drag the text or double-click it to edit again.
- **Mosaic**: cover a rectangular area or paint over it, with adjustable pixel and brush sizes.
- **Edit annotations**: select text or a shape and press `Delete` to remove it. Use `⌘Z` to undo and `⇧⌘Z` to redo. Adjust mosaic strokes with undo and redo.

You can also annotate Vault images from their context menu. Zooming the view does not change the image's actual resolution.

### Pin images

Pinning from the screenshot toolbar places the image at the current selection's position. You can also pin an image from its context menu in the Vault, or press `F2` to pin the latest image in recent-image history.

Pinned windows stay on top of other windows. Drag to move, scroll to resize, right-click to copy, and double-click or press `Esc` to close.

New screenshots retain the original selection's screen size when pinned with **Pin Latest Image**, including after restarting Clipato. Each image also remembers its last pinned position, including changes made by dragging, across restarts. New screenshots first appear at the original selection position. Older screenshots do not contain size information; imported images, long screenshots, and other ordinary images continue to fit the screen automatically.

Press `F5`, or select **Pinned Image Click-Through** from the menu bar menu, to send mouse actions through all pinned images to the windows underneath. Press it again or clear the menu item to interact with pinned images again. Customize this shortcut in **Keyboard Shortcuts**.

`F5` is included on first launch and when restoring defaults. If you already saved a shortcut configuration, assign this new action in **Keyboard Shortcuts**; your existing bindings stay intact.

## Continuous capture and collages

### Create a long screenshot with continuous capture

Use this for web pages, conversations, documents, and step-by-step instructions. You scroll the page and trigger each capture manually.

1. Press `F4` or choose **Continuous Area Capture** from the menu. Select and confirm an area to take the first screenshot.
2. Scroll the page, keeping some content in common with the previous capture, then press `F4` or click the capture button on the floating toolbar.
3. Repeat as needed. When finished, use the toolbar's finish action to open the collage workspace in long screenshot mode.
4. Check the automatic stitching result. If needed, adjust the tolerance range and click **Auto Stitch** again, or drag images and adjust seams manually.
5. Copy or export the result and choose where to save it.

During continuous capture, drag the floating toolbar's move handle to reposition the capture area. Guides remember the first capture's position and snap to it when nearby. Hold `Option` to temporarily disable snapping. After clicking the move handle, you can also use the arrow keys for fine adjustments or return to the first capture's position.

Automatic stitching needs shared text or graphics between images. Repeated patterns, fixed headers, and animations can affect alignment. Use **Undo Stitch** or adjust the layout manually if the result is unsuitable.

### Grid and freeform collages

Select images in the Vault and click **Grid / Freeform**. In a collection, select images and click **Collage · N Images**. Choosing **Stitch** opens the same workspace in long screenshot mode.

| Mode | How to use it |
| --- | --- |
| Grid | Set rows, columns, maximum image dimensions, and spacing to arrange images in regular cells |
| Freeform | Drag, resize, overlap, and reorder layers; optionally arrange images automatically |
| Long screenshot | Automatically align adjacent captures, or adjust image positions and seams manually |

Drag the thumbnails at the top to reorder images. The preview supports zooming and fitting to the window; its zoom level does not affect export dimensions. Clipato asks for confirmation before closing a workspace with unsaved changes.

## Screen recording

On **macOS 27 or later**, full-video recording can optionally include **the sound playing on your Mac** for reviewing screen activity and capturing still images later. System audio is off by default; microphone input is not captured. Keyframes and GIF recordings remain silent.

### Choose a recording type

Open **System Settings → Recordings** to choose the type for your next recording:

| Recording type | Best for | Saved content |
| --- | --- | --- |
| Direct recording · MP4 | Continuous screen activity for later review and frame captures | An MP4 video, optionally with system audio |
| Keyframes | Documents, slides, and instructions with infrequent screen changes | Images saved when the screen changes, plus a timeline; exportable as MP4 or GIF |

On macOS 27 or later, enable **Record System Audio** under **System Settings → Recordings → Direct recording · MP4**, or turn on the speaker button on the selection toolbar before starting. This option applies only to full video; pausing and resuming keeps audio and video together. On macOS 26 or earlier, the option is disabled with a note about the required system version.

**Advanced Options** is collapsed by default. Expand it to adjust the frame rate, maximum dimension, and other parameters. Keyframe sampling supports 1, 2, or 4 frames per second; a lower change threshold records smaller changes.

### Start, pause, and stop

1. Choose **Record Area** from the menu bar, or click **Start Recording** on the Recordings page.
2. Select and adjust the recording area, confirm the recording type on the toolbar, then start.
3. A green border marks the recording area. Use the floating toolbar to pause, resume, or stop. Paused time is excluded from the recording.
4. Click stop on the floating toolbar to finish and save.
5. Open **Recordings** in the Console to view the result. Double-click to play.

Move the pointer to the target display before starting. The recording area is fixed once recording begins.

### Record a GIF directly

1. Choose **Record GIF** from the menu bar menu or the Recordings page, then select and adjust the area.
2. The defaults are **30 fps and Balanced quality**. Click record on the toolbar to start without changing any settings.
3. Pause or resume from the floating toolbar, then click stop to finish. In normal mode, Clipato generates the complete GIF, saves it to the Vault, and copies it to the clipboard for pasting and sharing.

**In Privacy Mode, GIF recordings are copied to the clipboard without being automatically saved to the Vault or updating recent-image history.** Recording uses a temporary file for encoding, which is removed on completion. The clipboard does not include the temporary file path.

The dedicated GIF toolbar offers **10, 15, 24, or 30 fps**. Higher frame rates make motion smoother and usually increase file size. Quality presets set the maximum longest edge: **Smaller File at 800 px, Balanced at 1280 px, and More Detail at 1920 px**. Paused time is excluded, and GIF recordings contain no audio.

`F3` now starts and stops GIF recording. Area recording has no default shortcut. Existing area-recording bindings migrate while custom GIF and unrelated bindings stay intact; deliberately cleared shortcuts stay cleared. Customize bindings in **Keyboard Shortcuts**. When recording finishes, a brief desktop confirmation appears at the top center of the recorded display even with the console closed.

### Play and export keyframe recordings

The export menu for a keyframe recording offers:

- **MP4 / GIF**: play each frame for its original duration.
- **Export to Vault**: save the keyframes as separate images in chronological order for annotation or collages.

The original recording is retained. You can also open `player.html` in its recording folder for offline playback. To share a keyframe recording this way, copy the entire folder.

## Vault and collections

### Import, find, and display media

Click **Import Images** at the top of **Screenshot Vault** to import PNG, JPEG, HEIC, and other images readable by macOS. Supported formats depend on the file picker and system decoders. Importing preserves the original filename and file contents.

The Vault, Recordings, and collections support:

- Search, color tag filters, and sorting by time, file size, or name in ascending or descending order.
- **Overview**: the default mode, showing thumbnails in equally sized cells without bottom details. Hover to see collection badges.
- **Cards**: show names, file sizes, and other details appropriate to the media type.

The Vault and Recordings also offer an **All / Unfiled** filter. Unfiled shows media that has not been added to any collection. Adding an item to a collection removes it from this filtered view; it remains available under All.

### Select items and preview images

The Vault and collections use macOS Quick Look, the same preview you open by pressing Space in Finder.

| Action | Result |
| --- | --- |
| Click | Select one item; click the only selected item again to deselect it |
| `⌘` + click | Add or remove an item from the selection |
| `⇧` + click | Select a range from the selection anchor to the clicked item in the current sort order |
| `⌘A` | Select all items in the current filtered view; inside a text field, select its text instead |
| Double-click an image, or select it and press Space | Open the image preview |
| Press `←` / `→` in the preview | Move to the previous or next image in the current list order |
| Press Space or `Esc` in the preview | Close the image preview |

You can also click an image thumbnail in duplicate, similar image, QR code, or barcode results to open Quick Look. Available controls depend on your macOS version and the file format.

### Organize media with collections

Click `＋` beside **Collections** in the sidebar to create a collection. Right-click a collection to rename it, choose its folder color, change its order, or delete it.

Drag media from the Vault or Recordings list onto a sidebar collection to add it. You can also organize a selection with the **Add to Collection** menu.

Collections have a single level and cannot be nested. An image or recording can belong to multiple collections. They reference the same original file, so organizing media does not create extra copies.

| Action | Effect on the original file |
| --- | --- |
| Add to a collection | Add a collection membership; retain the original |
| Remove from a collection | Remove only that membership; retain the original and other memberships |
| Delete a collection | Delete the collection and its memberships; retain the originals |
| Move to Trash | Move the original file and remove it from all related collections |

When you manually move collected media to Trash, the confirmation identifies the affected collections. Files can be recovered from the system Trash; removed collection memberships need to be recreated.

## Image processing

### General workflow

Compression, resizing, format conversion, and grid slicing use this workflow. Batch renaming and detection are described below.

1. Open **Image Processing** in the sidebar and choose a tool. Click the tool name at the top to switch tools. If the new tool accepts the current selection, external images and folders stay in their original order.
2. Add or drop images into the tool, or click **Choose from Vault**. Compression, resizing, conversion, renaming and scanning also accept multiple folders, with an option to include subfolders. External files stay outside the Vault.
3. Open **Options**, **Rename Preview** or **Start Scan**. To edit the inputs, use **Back** or choose **Choose Source** from the tool menu. Grid slicing and GIF or video conversion take one file at a time. Drop a new file to replace the current selection.
4. Click **Choose Location and Export…** to save the results.

Compression, resizing, format conversion, and grid slicing create new files and retain the originals. **Batch Rename changes the selected filenames directly**, including external files. Review the naming preview before applying it.

### Compress, resize, and convert

| Tool | Key options |
| --- | --- |
| Compress Images | Set a target size per image; optionally allow resizing when needed to preserve as much quality as possible within that size |
| Resize Images | Choose one or more output sizes, with proportional fitting, white padding, center cropping, and custom width and height |
| Convert Format | Export JPEG, PNG, or WebP; JPEG fills transparent areas with white, while PNG and WebP can retain transparency |

You can combine these operations on the same page, such as resizing images, converting their format, and compressing them to a target size. Animated images are processed using only their first frame; animation is not preserved. Clipato asks you to adjust the settings if the target size cannot be reached or the dimensions are outside the supported range.

### Grid slicing

1. Select one image and open **Grid Slicing**.
2. Adjust the square crop first: drag inside the selection to move it, drag its corners to resize it, or enter its width and height.
3. Click **Next: Grid Settings** and choose a **4-tile** or **9-tile** grid.
4. Set the tile size and **Source Gap**, then check the publishing layout preview.
5. Export and publish the numbered tiles from left to right, then top to bottom.

**Source Gap skips the corresponding source pixels when generating the tiles** to compensate for the gaps between tiles on the publishing platform. As a result, joining the exported tiles without gaps will not reconstruct the complete original. Set the gap to `0` if you do not need this compensation.

### Batch rename

Select at least two images, or select at least two complete videos in Recordings or a collection, then open **Batch Rename**. All selected items must be of the same type. Keyframe recording archives are excluded from batch renaming.

Set the **prefix, starting number, increment, and number of digits**. Compare the original and proposed names, then click **Apply Rename**. Numbering follows the current list order, and file extensions are preserved.

For example, naming JPG images with the prefix `Trip_`, a starting number of `1`, and `3` digits produces names such as `Trip_001.jpg` and `Trip_002.jpg`.

### QR codes and barcodes

Open **Image Processing → QR Code / Barcode Filter** and add images or folders, or click **Choose from Vault**. Detection runs locally, one image at a time, and shows only matching images. Preview a result, reveal its file in Finder, or choose **View Contents**. Animated images use only their first frame.

Missing, damaged, or oversized images are listed separately with their filenames and failure reasons while the remaining images continue scanning. Failed files are not treated as having no codes, and their files and index records are unchanged. Valid matches can still be returned to the vault.

For vault images, choose **Show and Select in Vault** to return to the library with only matching images shown and selected. Continue with the usual export, Trash, tag, and collection actions. Choose **Clear Filter** to restore the list.

The vault toolbar's overlapping-squares **Image Scanning and Recognition** menu also contains a **QR Code / Barcode Recognition** submenu. Recognition, export, and batch image processing use the selected images when a selection exists. With no selection, they use the current filtered list after confirming its scope and count. Duplicate and similarity detection follow the same rule. Moving files to Trash still requires an explicit selection and confirmation.

You can also right-click a single image in the vault or a collection and choose **View QR Code / Barcode Contents**. The dialog groups multiple codes by QR code or barcode and lets you copy each original text value. URLs are displayed as text and are not opened automatically.

### Find duplicate files and similar images

In **Image Processing**, select a tool under **Image Scanning and Recognition**, then add images or folders. To check complete videos, first select at least two complete videos in Recordings or a collection, then open the **Find Duplicates and Similar Images** menu at the top, marked by overlapping squares, and choose **Find Duplicate Files**.

| Detection method | Supported media | Purpose |
| --- | --- | --- |
| Find Duplicate Files | Images and complete videos | Find files with identical contents, even if their filenames differ |
| Find Similar Images | Images | Find candidates that differ in quality or dimensions, or contain part of another image |

In **Find Duplicate Files**, add or drop multiple images and folders, or choose images from the Vault. Subfolders are included by default. Overlapping locations are scanned once. External files stay outside the Vault. The scan compares file contents across JPEG, PNG, GIF, WebP, HEIC, AVIF, TIFF, BMP, SVG, PSD, camera RAW and other image formats. Thumbnail support depends on the system decoder.

After a scan, Clipato preselects duplicates with paired parentheses in their filenames, such as `Photo(1).jpg` or `Photo（copy）.jpg`. If every name in a group contains parentheses, the first file stays unselected. If none do, the whole group stays unselected.

**Select Duplicate Copies** keeps the first file in each group without parentheses when available and selects the rest. You can also select by keyword, filename ending such as `-copy`, or extension such as `.jpg`. If every file matches, the first one stays unselected. Choose **Keep This File** to keep a specific file and select the rest of its group.

Review the paths, selected count and size, then click **Move to Trash** and confirm. Clipato checks the files again before moving them and keeps at least one copy per duplicate group. Review similar images individually.

## Exporting and sharing

Select images in the Vault or a collection and open the **Export / Export Images** menu. Batch exports follow the current display order.

| Export option | Results and settings |
| --- | --- |
| Images / PDF… | Export separate PNG or JPEG files, or create a PDF with one image per page; JPEG and PDF support quality adjustment |
| ZIP Archive… | Package files in the chosen format for sharing multiple images together |
| MP4 / GIF… | Turn multiple images into a video or animation; quick options offer 1, 5, and 15 fps, with custom values under Advanced Options |

PNG output is lossless. For JPEG and PDF, `100%` means the highest encoding quality. In MP4 and GIF exports, each image becomes one frame. Lower frame rates keep each image on screen longer; the minimum is `1 fps`.

For WebP, use **Image Processing → Convert Format**. Separate image exports do not directly overwrite files with the same name. For single-file exports such as PDF, ZIP, MP4, and GIF, confirm replacement in the system save dialog if you choose an existing file.

Screenshots, collages, GIFs, image and recording exports, Skill exports, and storage-location selection share the latest output folder. Importing, choosing image-processing sources, and adding images share a separate input folder. Both persist across restarts. Browsing to a new folder remembers it even when you cancel. Confirming a directory remembers that folder; saving a file remembers its parent. Reauthorizing storage always opens the specific original directory that needs permission.

## Settings and data management

### Language, appearance, and shortcuts

Under **Language & Appearance**, choose system, light, or dark appearance, select a color scheme, and adjust the Console font size. The interface language follows the system by default and supports English, Simplified Chinese, Traditional Chinese, Japanese, Korean, and Tibetan.

Menus, image-processing errors, source labels and searches, default export filenames, and keyframe players use the current language. The bundled offline privacy notice is also available in all six languages, with a language selector in its window. Existing media fields, filenames, and user-defined naming rules remain unchanged.

In **Keyboard Shortcuts**, click a shortcut field and press the new key combination. You can clear a binding or restore defaults. Choose **Disable Shortcuts** from the menu to temporarily disable global shortcuts while keeping their settings.

### Save locations and storage limits

- **System Settings → Save Locations**: choose separate locations for screenshots and images, and for recordings. New locations apply to future content; existing files are not moved automatically.
- **System Settings → Storage Management**: set a shared limit for images and recordings. Storage is unlimited by default. Click **Save Settings** after making changes.
- **Storage ring at the bottom of the sidebar**: inspect space used by images, recordings, caches, and access logs. Logs count toward total disk usage, but not toward the image and recording storage limit.

Open warning details from the icon on the storage card. The top-right **×** only closes the dialog. **Ignore Storage Warning Only** clears the current capacity error and saves its ignored state locally without changing image records.

An externally moved or renamed file can leave its old path in the index. **Ignore and Remove Stale Entries**, available in storage warnings and barcode failure details, confirms the count and rechecks each file before removing only confirmed-missing image records, collection memberships, and recent-history references. Files on disk are retained. Unavailable directories, permission errors, and existing damaged files keep their records. Removed entries no longer take part in later storage, barcode, or vault operations; no stored fields are rewritten and no replacement filename is guessed.

Automatic cleanup is off by default. When enabled, it moves only the oldest eligible images to Trash; **recordings are not deleted automatically**. By default, collected images, color-tagged images, and images from the last 7 days are protected.

Moving files to Trash does not release their disk space until the system Trash is emptied.

### Automatic screenshot and recording names

Open **System Settings → Automatic Naming**, edit the screenshot and recording rules separately, check the previews, and click **Save Settings**. Rules apply to newly created screenshots and recordings. Existing files, imports, and output names explicitly supplied by CLI or MCP are unchanged. Keyframe recordings display the recording name while keeping their internal frame sequence unchanged.

| Syntax | Meaning |
| --- | --- |
| Fixed text | Your own prefix or separator, such as `ProjectA_` |
| `{date}` | Date in `yyyy-MM-dd` format |
| `{time}` | Time in `HH.mm.ss` format |
| `{index}` | Incrementing number with at least 3 digits by default, such as `001` |
| `{index:4}` | Pad to at least 4 digits; supports 1–12 digits and expands when needed |

The default screenshot rule is `截图 {date} {time}_{index}`, for example `截图 2026-10-20 14.30.00_001.png`. Recordings use `录屏` as their default prefix. Replace this text with your preferred prefix. The output format adds the extension automatically; do not include it in a rule.

Screenshots and recordings use separate number sequences that continue after restarting. Saving a rule does not reset the sequence. Previews do not use a number; cancelled or failed operations may leave gaps.

### Permission status

Open **Security Settings → Permissions → Screen Recording** to see **Authorized / Not Authorized**. Choose **Grant Access** when permission is missing or **Manage Permissions** when it is granted; both open the relevant macOS settings page. Screenshots and recordings share this permission. On macOS 27 or later, full-video recording can optionally include system audio; microphone input is not captured.

The draggable `Clipato.app` card in Security Settings points to the app you are currently using. If the system page does not accept a drop, click **+** in the Screen Recording list, select the current app, and turn its switch on. The app can be in any local folder. Returning to Clipato refreshes the status; if it still shows Not Authorized, quit Clipato completely and reopen it.

### Launch at login

**Security Settings → Launch at Login** is off by default. Enable it to start Clipato in the menu bar automatically when you log in to your Mac. Installing Clipato, launching it, or opening settings does not add a login item. The app requests registration only when you select this checkbox.

You can select the checkbox on first use, before a login item has been registered. If registration fails, Clipato shows the error returned by macOS.

The switch shows **On / Awaiting Approval / Off**. Awaiting Approval means you must allow it in macOS Login Items settings.

If macOS requires approval, click **Open Login Items Settings** and allow Clipato there. Turn the option off to remove its login item.

To add it manually, click **Open Login Items Settings** to open the system page, then drag the `Clipato.app` icon provided in Clipato's settings into **Open at Login**. You can also click **+** below the system list and select this app. The button and drag source do not register a login item themselves; manual setup takes effect only after you add the app in System Settings.

### Privacy mode

Open **Security Settings → Privacy** and select **Enable Privacy Mode**. It is off by default.

When enabled, screenshots are not automatically added to the Vault, and new recent-image history is not recorded. GIF recordings are copied to the clipboard without being automatically saved to the Vault; temporary encoding files are removed on completion. Existing media and history are retained. Explicit saves and exports, plus MP4 and keyframe recordings, still write files to their respective locations.

Privacy mode turns off **Allow External Automation Calls** and **Enable MCP Service**, and prevents them from being enabled. Leaving privacy mode restores neither switch. To use Skills or CLI again, manually enable **Allow External Automation Calls** under **AI Terminal → Automation Access**; MCP also requires its separate service switch.

### Clear operation history and clean up data

These actions affect different data:

| Location | What is cleared |
| --- | --- |
| Menu bar menu → Clear Operation History | Recent-image history; media, currently pinned windows, and the system clipboard are retained |
| Bottom of System Settings → Clean Up Data… | Choose Vault images, recordings, collections, and operation history separately on the confirmation page, then run cleanup |

Cleaning up media moves its files to the system Trash. Selecting only collections does not delete the original media. Deleted collections and operation history cannot be restored within the app; settings are retained. Finish any active capture, recording, editing, or image processing operation before cleaning up data.

### Check for updates

Open **System Settings → About & Updates** to view the current version and click **Check for Updates**.

Clipato compares its version with the highest stable `vMAJOR.MINOR.PATCH` tag in the [GitHub repository](https://github.com/ehehrun/clipato); Nightly tags are excluded. When a new version is available, click **Go to Download** to open GitHub Releases and download it. Update checks run only when you request them; new versions are not installed automatically.

If GitHub cannot be reached, a dialog offers **Go to Repository** so you can check for updates manually. Clipato no longer uses a separate update JSON file, backup sources, or the previous daily request limit and result cache.

## AI collaboration

This feature is optional. Screenshots, recordings, and image processing in the app do not require it. Skills, MCP clients, and command-line operations require **Allow External Automation Calls**. MCP additionally requires **Enable MCP Service**. Both switches are off by default and cannot be enabled in privacy mode; Skills and ordinary CLI commands work with the MCP service off.

### Install the Clipato Skill

1. Open **AI Terminal → Automation Access** and select **Allow External Automation Calls**.
2. In **Skills**, click **Install to Codex** or **Install to Claude Code**. No MCP connection is needed.
3. Start a new conversation in that client on the same Mac, then ask Clipato to capture the screen, organize media, or process images. In Codex, you can explicitly invoke `$clipato`; in Claude Code, use `/clipato`.

| Option | Where the Skill is saved |
| --- | --- |
| Install to Codex | `~/.agents/skills/clipato` |
| Install to Claude Code | `~/.claude/skills/clipato` |
| Export Skill… | A `clipato` folder inside the location you choose |

If the destination already exists, Clipato asks before replacing its entire contents. Other Skills and client configuration are retained. The exported Skill is intended for a local client that can run commands on this Mac; uploading it to Claude on the web does not grant access to your Mac. After moving `Clipato.app`, reopen it from the new location and reinstall or export the Skill again to update its executable path.

For example: “Compress these images to 500 KB each and keep the originals,” or “Preview a batch renaming plan; do not apply it before confirmation.” Screenshot and screen recording calls still require macOS Screen Recording permission.

### Connect through MCP

1. Enable **Allow External Automation Calls** under **AI Terminal → Automation Access**.
2. Under **AI Terminal → MCP Service**, select **Enable MCP Service**. This separate switch starts off even if you allowed external calls in an earlier version.
3. Click **Copy MCP Configuration**, add it to your client, and reload its connection. Configuration copying is available only while both switches are on. The `clipato mcp` command also requires both switches.

You can also select **Enable MCP Service** directly. If the master switch is off, Clipato asks you to confirm external automation access before enabling both switches. Canceling leaves permissions unchanged.

Turning off **Enable MCP Service** disconnects MCP sessions and cancels their active tasks. Skills, ordinary CLI calls, and their active tasks remain permitted while the master switch is on. Turning the service off and on does not restore an old MCP session; reconnect your client.

While **Allow External Automation Calls** is off, all Skill, MCP, and command-line business calls are blocked, including calls from previously connected clients. Turning it off also turns off the MCP service, revokes existing sessions, and cancels all active automation tasks with cleanup. Completed writes are not undone. Enabling the master switch again leaves the MCP service off; enable it separately and reconnect your client if needed. Command-line help, version information, `permissions` diagnostics, and `tools [NAME]` capability definitions remain available while both switches are off.

**Allow Automation Requests to Move Items to Trash** is off by default. Even when enabled, each batch requires your confirmation in Clipato. Automation does not provide permanent deletion or a tool to clear all data at once.

View MCP and all command-line calls under **Access Log → View Log**, including original arguments, outcomes, and duration. Process information comes from the system; MCP client names and versions are self-reported. Logging does not read image file contents or store complete responses.

Set the total log storage limit under **AI Terminal → Access Log**. The default is **20 MB**; enter an integer from **1–1024 MB** and save. The active log and rotated files share this limit. The oldest log files are deleted automatically when the limit is exceeded; lowering the limit also removes older logs.

If you move the app, reinstall its Skill and copy its MCP configuration again to update the executable paths.

## FAQ

### Why is there no window after launch?

Clipato runs in the menu bar by default. Click its menu bar icon and choose **Console** to open it. Closing the Console does not quit the app.

### What if screenshot or recording permission is denied?

Check the status under **Security Settings → Permissions → Screen Recording** and click **Grant Access**, or click **Open Screen Recording Permissions** in the **User Guide**. Follow the macOS prompts; returning to Clipato refreshes the status. If it still shows Not Authorized, quit Clipato completely and reopen it. When using an AI client or terminal, grant permission to the application identified by the system prompt.

### Why does F2 do nothing?

When there is no recent-image record, **Pin Latest Image** is disabled and `F2` does nothing. After clearing history or deleting the image referenced by that record, complete another screenshot, import an image, or explicitly pin an image to create a new record. New screenshots do not update this history in privacy mode.

### Does a large library load every original image at once?

Lists load thumbnails as needed. The corresponding images are read when you open a preview, edit them, or run processing. Reducing output dimensions can lower memory use when batch processing large images.

### Why did converting an image make the file larger?

File size depends on the format, image contents, and encoding quality. PNG preserves lossless pixels and is not necessarily smaller than JPEG. To meet an upload limit, use **Compress Images** and set a target file size.

### What limitations should I know about?

- System audio is available only for full-video recording on macOS 27 or later. Keyframes and GIF recordings are silent, and microphone recording is not supported. Capture and recording areas cannot span multiple displays.
- Image processing and similarity detection use only the first frame of animated images.
- Searching for text inside images across the entire Vault is not currently available.
- Similarity detection requires human review. Stitching screenshots with complex content may need manual adjustments.

## License

Clipato is licensed under the [MIT License](LICENSE). Copyright (c) 2026 ehehrun.

Third-party components retain their original terms. See libwebp's [license](Vendor/libwebp/COPYING) and [patent grant](Vendor/libwebp/PATENTS).
