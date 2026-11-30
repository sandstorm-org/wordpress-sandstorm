// Sandstorm owns the address bar. Report the route of the grain document.
(() => {
    // Older shells interpolate the reported path into /_sandstorm-init without
    // escaping it. Carry complex routes as one URL-safe path segment.
    const relay = '/_sandstorm/route/';
    if (location.pathname.startsWith(relay)) {
        const token = location.pathname.slice(relay.length);
        try {
            if (!/^[A-Za-z0-9_-]+$/.test(token)) throw new Error();
            const route = atob(token.replace(/-/g, '+').replace(/_/g, '/'));
            const url = new URL(route, location.origin);
            if (!route.startsWith('/') || url.origin !== location.origin ||
                url.pathname.startsWith('/_sandstorm') || url.pathname.startsWith('//')) throw new Error();
            location.replace(url.href);
        } catch {
            document.body.textContent = 'Invalid WordPress link. Open the grain from your Sandstorm grain list.';
        }
        return;
    }
    if (window.parent === window || window.frameElement) return;

    function reportPath() {
        const route = location.pathname + location.search + location.hash;
        // Browser location components already percent-encode non-ASCII text.
        const path = /^\/[A-Za-z0-9/._~-]*$/.test(route) ? route :
            relay + btoa(route).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
        window.parent.postMessage({setPath: path}, '*');
    }

    // WordPress editors also navigate without loading another document.
    for (const method of ['pushState', 'replaceState']) {
        const original = history[method];
        history[method] = function (...args) {
            const result = original.apply(this, args);
            reportPath();
            return result;
        };
    }
    window.addEventListener('pageshow', reportPath);
    window.addEventListener('popstate', reportPath);
    window.addEventListener('hashchange', reportPath);
    reportPath();
})();
