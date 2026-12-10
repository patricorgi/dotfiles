# Background PDF preview

PDF pages render on demand, at a maximum of 1600 pixels on the longest side.
Moving the cursor cancels the preview display; it leaves the render running so
the page is cached when you return. A render times out after 15 seconds.
To retry a failed render, move away and return after a few seconds.

Local and SSHFS PDFs have separate queues. Each runs one render at a time and
holds up to eight waiting pages. When a queue fills, the oldest waiting page
is dropped; the running page finishes. Multiple requests for the same page
share one render. Normal page scrolling and `.nopreview` still work.

Under `/Users/*/SSHFS/`, Yazi checks for changes to the hovered PDF every two
seconds once a render finishes. The mount's five-second metadata cache can
delay detection. Changes that preserve both modification time and size cannot
be detected by this check.
