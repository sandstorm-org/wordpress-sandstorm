// Run with PLAYWRIGHT_MODULE pointing at an installed Playwright module.
const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const browserAssets = path.join(__dirname, '..', 'runtime', 'browser');
const script = fs.readFileSync(path.join(browserAssets, 'grain-path.js'), 'utf8');
const relay = fs.readFileSync(path.join(browserAssets, 'grain-route.html'), 'utf8');
const http = require('node:http');
const editor = '/wp-admin/post.php?post=6&action=edit';

async function listen(handler) {
    const server = http.createServer(handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    return server;
}
const origin = server => 'http://127.0.0.1:' + server.address().port;

(async () => {
    const browser = await chromium.launch({executablePath: process.env.CHROMIUM});
    const grainServer = await listen((req, res) => {
        const url = new URL(req.url, 'http://localhost');
        if (url.pathname === '/_sandstorm-init') {
            const params = url.searchParams;
            if ([...params.keys()].join(',') !== 'sessionid,path') {
                res.writeHead(400).end('Invalid initializer parameters');
            } else {
                res.writeHead(303, {Location: params.get('path')}).end();
            }
        } else if (url.pathname === '/grain-path.js') {
            res.writeHead(200, {'Content-Type': 'application/javascript'}).end(script);
        } else {
            res.writeHead(200, {'Content-Type': 'text/html'}).end(url.pathname.startsWith('/_sandstorm/route/')
                ? relay : '<script src="/grain-path.js"></script><a href="' + editor + '">Edit</a>');
        }
    });
    const grain = origin(grainServer);
    let encodePath;
    const shellServer = await listen((req, res) => {
        res.writeHead(200, {'Content-Type': 'text/html'}).end(`<iframe></iframe><script>
            const frame = document.querySelector('iframe');
            onmessage = event => {
                if (event.source === frame.contentWindow && event.data.setPath)
                    history.replaceState({}, '', '/grain/example' + event.data.setPath);
            };
            const path = location.href.slice((location.origin + '/grain/example').length);
            frame.src = '${grain}/_sandstorm-init?sessionid=test&path=' + (${encodePath} ? encodeURIComponent(path) : path);
        </script>`);
    });
    const shell = origin(shellServer) + '/grain/example';
    try {
        for (encodePath of [false, true]) {
            const page = await browser.newPage();
            await page.goto(shell + '/');
            await page.frameLocator('iframe').getByText('Edit').click();
            await page.frames()[1].waitForURL(grain + editor);
            for (const route of [editor, '/wp-admin/site-editor.php?search=caf%C3%A9%26tea+cup#details']) {
                const frame = page.frames()[1];
                if (frame.url() !== grain + route) {
                    await frame.evaluate(path => history.pushState({}, '', path), route);
                }
                const bookmark = shell + '/_sandstorm/route/' + Buffer.from(route).toString('base64url');
                await page.waitForURL(bookmark);
                await page.reload();
                await page.frameLocator('iframe').getByText('Edit').waitFor();
                assert.equal(page.frames()[1].url(), grain + route);
            }
            await page.close();
        }
        console.log('WordPress editor deep links reload with both Sandstorm initializer formats.');
    } finally {
        await browser.close();
        shellServer.close();
        grainServer.close();
    }
})().catch(error => { console.error(error); process.exitCode = 1; });
