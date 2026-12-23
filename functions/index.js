/**
 * Cloudflare Pages Function — Root Parameter Router for fixem.elvisiongroup.com
 *
 * Supported URLs (ZERO redirect, preserves fbclid & all UTM parameters):
 *   - https://fixem.elvisiongroup.com/?server=1   (or ?s=1 / ?v=1 / ?server1) -> Server 1
 *   - https://fixem.elvisiongroup.com/?server=2   (or ?s=2 / ?v=2 / ?server2) -> Server 2
 *   - https://fixem.elvisiongroup.com/            (sticky 50/50 split via cookie)
 */
export async function onRequestGet(context) {
  const url = new URL(context.request.url);
  const params = url.searchParams;

  const p = (params.get("server") || params.get("s") || params.get("v") || "").toLowerCase();
  let server = "";

  if (p === "2" || p === "server2" || params.has("server2")) {
    server = "2";
  } else if (p === "1" || p === "server1" || params.has("server1")) {
    server = "1";
  }

  let shouldSetCookie = false;
  if (!server) {
    const cookieHeader = context.request.headers.get("Cookie") || "";
    const match = cookieHeader.match(/(?:^|;\s*)fixem_srv=(1|2)(?:;|$)/);
    if (match) {
      server = match[1];
    } else {
      server = Math.random() < 0.5 ? "1" : "2";
      shouldSetCookie = true;
    }
  }

  const folder = server === "2" ? "highticket_gpt" : "highticket_gemini";
  const assetUrl = new URL(`/${folder}/index.html`, url.origin);
  const assetRes = await context.env.ASSETS.fetch(assetUrl);

  if (!assetRes.ok) {
    return new Response(`Server ${server} unavailable`, { status: 404 });
  }

  let html = await assetRes.text();

  // Rewrite relative image paths so they resolve cleanly from root domain `/`
  // without using <base href> (which would break in-page #anchor links).
  html = html
    .replaceAll('src="images/', `src="/${folder}/images/`)
    .replaceAll("src='images/", `src='/${folder}/images/`)
    .replaceAll('href="images/', `href="/${folder}/images/`);

  const headers = new Headers(assetRes.headers);
  headers.set("Content-Type", "text/html; charset=utf-8");
  headers.set("Cache-Control", "no-store, no-cache, must-revalidate");
  headers.set("Vary", "Cookie");
  headers.set("X-Fixem-Server", `server-${server}`);

  if (shouldSetCookie) {
    headers.append(
      "Set-Cookie",
      `fixem_srv=${server}; Path=/; Max-Age=2592000; SameSite=Lax; Secure`
    );
  }

  return new Response(html, { status: 200, headers });
}
