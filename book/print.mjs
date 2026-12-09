// Prints a print-ready HTML document to PDF with the machine's Chrome.
//
//     node book/print.mjs book/build/cauldron.html book/build/cauldron.pdf
//
// No package is needed: the browser is driven over the DevTools protocol
// with the WebSocket client built into Node. The page does its own
// pagination through CSS (see the book's print stylesheet); this script
// prints it and puts the page number in the footer.

import { spawn } from "node:child_process";
import { existsSync, rmSync } from "node:fs";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [htmlPath, pdfPath] = process.argv.slice(2);

if (!htmlPath || !pdfPath) {
  console.error("usage: node book/print.mjs <input.html> <output.pdf>");
  process.exit(2);
}

const chrome =
  process.env.CHROME_PATH ||
  [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
  ].find((candidate) => existsSync(candidate));

if (!chrome) {
  console.error("No Chrome, Chromium, Edge or Brave found. Set CHROME_PATH.");
  process.exit(2);
}

// A wedged renderer, a stalled printer or a dropped socket must not hang the
// script forever; every wait below gives up after this long. See "Printing the
// PDF" in book/contributing.md before changing the default.
const CALL_TIMEOUT = Number(process.env.CDP_TIMEOUT_MS || 300_000);

// Node's WebSocket does not keep the event loop alive by itself; this
// interval does, so the awaits below can wait for the browser's answers.
const keepalive = setInterval(() => {}, 1000);
const profile = await mkdtemp(join(tmpdir(), "cauldron-book-"));

const browser = spawn(
  chrome,
  [
    "--headless=new",
    "--disable-gpu",
    "--no-sandbox",
    "--disable-dev-shm-usage",
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-extensions",
    `--user-data-dir=${profile}`,
    "--remote-debugging-port=0",
    "about:blank",
  ],
  // detached puts the browser in its own process group, so cleanup can signal
  // everything it spawned. Killing only the direct child would orphan Chrome
  // when CHROME_PATH points at a wrapper script instead of the binary.
  { stdio: "ignore", detached: true },
);

// Everything this script waits on hangs off the browser: the DevTools port,
// the WebSocket, a CDP call, the page load event. If the browser or its socket
// goes away, all of them must be failed, or the finally block below — the only
// thing that kills Chrome — never runs and a headless Chrome is orphaned.
const waiters = new Set();

function failWaiters(error) {
  for (const fail of [...waiters]) fail(error);
  waiters.clear();
}

browser.once("exit", (code, signal) => {
  failWaiters(new Error(`Chrome exited before printing finished (${signal ?? `code ${code}`}).`));
});
browser.once("error", (error) => failWaiters(error));

// Ctrl-C must not skip cleanup: a bare signal kills Node without running the
// finally block, so turn it into the same rejection the other failures use.
let interruptedBy = null;

for (const [signal, code] of [
  ["SIGINT", 130],
  ["SIGTERM", 143],
  ["SIGHUP", 129],
]) {
  process.once(signal, () => {
    interruptedBy = code;
    const waiting = waiters.size;

    // Nothing is awaiting an answer, so no rejection will reach the finally
    // block: clean up here and leave.
    if (waiting === 0) {
      signalBrowser(browser, "SIGKILL");
      try {
        rmSync(profile, { recursive: true, force: true });
      } catch {
        // best effort
      }
      process.exit(code);
    }

    failWaiters(new Error(`Interrupted (${signal}).`));
  });
}

// Last-ditch guard: however this process ends, do not leave a browser behind.
process.on("exit", () => {
  if (browser.exitCode === null || browser.signalCode === null) signalBrowser(browser, "SIGKILL");
});

let socket;

try {
  const { port, path } = await waitForPort(join(profile, "DevToolsActivePort"));
  socket = new WebSocket(`ws://127.0.0.1:${port}${path}`);
  await once(socket, "open");

  const call = cdp(socket);
  const { targetInfos } = await call("Target.getTargets");
  const page = targetInfos.find((target) => target.type === "page");
  if (!page) throw new Error("Chrome opened no page to print.");

  const { sessionId } = await call("Target.attachToTarget", {
    targetId: page.targetId,
    flatten: true,
  });

  await call("Page.enable", {}, sessionId);

  const loaded = event(socket, "Page.loadEventFired", sessionId);
  await call("Page.navigate", { url: pathToFileURL(resolve(htmlPath)).href }, sessionId);
  await loaded;

  await call(
    "Runtime.evaluate",
    {
      awaitPromise: true,
      expression: `(async () => {
        await document.fonts.ready;
        await Promise.all([...document.images].map((image) =>
          image.complete ? null : new Promise((done) => { image.onload = done; image.onerror = done; })
        ));
      })()`,
    },
    sessionId,
  );

  const { stream } = await call(
    "Page.printToPDF",
    {
      printBackground: true,
      preferCSSPageSize: true,
      ...(process.env.PAGE_RANGES ? { pageRanges: process.env.PAGE_RANGES } : {}),
      displayHeaderFooter: true,
      generateDocumentOutline: process.env.OUTLINE !== "false",
      transferMode: "ReturnAsStream",
      headerTemplate: "<span></span>",
      footerTemplate: `<div style="width:100%;font-family:Georgia,serif;font-size:9px;color:#6b6459;text-align:center;">
        <span class="pageNumber"></span>
      </div>`,
    },
    sessionId,
  );

  // The PDF comes back as a stream rather than one base64 string: a book is large enough
  // that the single return stalls the browser's printer.
  const parts = [];
  let offset = 0;

  while (true) {
    const chunk = await call("IO.read", { handle: stream, offset, size: 1 << 20 }, sessionId);
    if (chunk.data) {
      const bytes = Buffer.from(chunk.data, chunk.base64Encoded ? "base64" : "utf8");
      parts.push(bytes);
      offset += bytes.length;
    }
    if (chunk.eof) break;
  }

  await writeFile(resolve(pdfPath), Buffer.concat(parts));
  console.log(`Wrote ${resolve(pdfPath)}`);
} catch (error) {
  console.error(`print: ${error.message}`);
  process.exitCode = interruptedBy ?? 1;
} finally {
  if (socket && socket.readyState === WebSocket.OPEN) socket.close();
  clearInterval(keepalive);
  // Chrome keeps writing to the profile while it shuts down, so the directory
  // can only be removed once the process is really gone.
  await stopBrowser(browser);
  await rm(profile, { recursive: true, force: true }).catch(() => {});
}

async function waitForPort(file) {
  for (let attempt = 0; attempt < 150; attempt += 1) {
    try {
      const text = await readFile(file, "utf8");
      const [port, path] = text.split("\n");
      if (port && path) return { port: port.trim(), path: path.trim() };
    } catch {
      // not written yet
    }
    if (browser.exitCode !== null || browser.signalCode !== null) break;
    await new Promise((done) => setTimeout(done, 100));
  }
  throw new Error("Chrome did not open its debugging port.");
}

function once(target, name) {
  return new Promise((done, fail) => {
    const settle = () => {
      target.removeEventListener(name, onName);
      target.removeEventListener("close", onClose);
      target.removeEventListener("error", onError);
      waiters.delete(abort);
    };
    const abort = (error) => {
      settle();
      fail(error);
    };
    const onName = () => {
      settle();
      done();
    };
    const onClose = () => abort(new Error("The connection to Chrome closed before it opened."));
    const onError = () => abort(new Error("The connection to Chrome failed before it opened."));

    target.addEventListener(name, onName);
    target.addEventListener("close", onClose);
    target.addEventListener("error", onError);
    waiters.add(abort);
  });
}

function event(target, method, sessionId) {
  return new Promise((done, fail) => {
    const settle = () => {
      clearTimeout(timer);
      target.removeEventListener("message", listener);
      target.removeEventListener("close", onClose);
      target.removeEventListener("error", onError);
      waiters.delete(abort);
    };
    const abort = (error) => {
      settle();
      fail(error);
    };
    const listener = (message) => {
      const decoded = JSON.parse(message.data);
      if (decoded.method === method && (decoded.sessionId || null) === (sessionId || null)) {
        settle();
        done(decoded.params);
      }
    };
    const onClose = () => abort(new Error(`The connection to Chrome closed before ${method}.`));
    const onError = () => abort(new Error(`The connection to Chrome failed before ${method}.`));
    const timer = setTimeout(
      () => abort(new Error(`${method} did not fire within ${CALL_TIMEOUT / 1000}s.`)),
      CALL_TIMEOUT,
    );

    target.addEventListener("message", listener);
    target.addEventListener("close", onClose);
    target.addEventListener("error", onError);
    waiters.add(abort);
  });
}

function cdp(target) {
  let next = 0;
  const pending = new Map();

  // Any call still awaiting an answer can never get one once the socket is
  // gone, so reject them all instead of leaving the script asleep forever.
  const drop = (error) => {
    for (const { fail } of [...pending.values()]) fail(error);
    pending.clear();
  };

  target.addEventListener("message", (message) => {
    const decoded = JSON.parse(message.data);
    if (!decoded.id || !pending.has(decoded.id)) return;

    const { done, fail } = pending.get(decoded.id);
    pending.delete(decoded.id);
    if (decoded.error) fail(new Error(decoded.error.message));
    else done(decoded.result);
  });

  target.addEventListener("close", () => drop(new Error("The connection to Chrome closed.")));
  target.addEventListener("error", () => drop(new Error("The connection to Chrome failed.")));
  waiters.add(drop);

  return (method, params = {}, sessionId = null) =>
    new Promise((done, fail) => {
      if (target.readyState !== WebSocket.OPEN) {
        fail(new Error(`${method}: not connected to Chrome.`));
        return;
      }

      const id = (next += 1);
      const timer = setTimeout(() => {
        if (!pending.has(id)) return;
        pending.delete(id);
        fail(new Error(`${method} did not answer within ${CALL_TIMEOUT / 1000}s.`));
      }, CALL_TIMEOUT);

      pending.set(id, {
        done: (value) => {
          clearTimeout(timer);
          done(value);
        },
        fail: (error) => {
          clearTimeout(timer);
          fail(error);
        },
      });

      target.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });
}

// Ends the browser: SIGTERM first so Chrome can flush its profile, a short
// grace period, then SIGKILL for anything still standing.
async function stopBrowser(browser) {
  signalBrowser(browser, "SIGTERM");
  if (!(await waitForExit(browser, 5000))) signalBrowser(browser, "SIGKILL");
  // Helper processes can outlive the main one and keep the profile open.
  signalBrowser(browser, "SIGKILL");
  await new Promise((done) => setTimeout(done, 200));
}

// Chrome is its own process group leader (see spawn above); signal the whole
// group so helpers and wrapper-launched children go too. Fall back to the
// direct child if there is no group to signal.
function signalBrowser(browser, signal) {
  try {
    process.kill(-browser.pid, signal);
    return;
  } catch {
    // no such group: either it is gone or it was never detached
  }
  try {
    browser.kill(signal);
  } catch {
    // already exited
  }
}

function waitForExit(browser, ms) {
  if (browser.exitCode !== null || browser.signalCode !== null) return Promise.resolve(true);
  return new Promise((done) => {
    const onExit = () => {
      clearTimeout(timer);
      done(true);
    };
    const timer = setTimeout(() => {
      browser.removeListener("exit", onExit);
      done(false);
    }, ms);
    browser.once("exit", onExit);
  });
}
