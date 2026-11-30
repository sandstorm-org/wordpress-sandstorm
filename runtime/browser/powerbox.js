// Match replies to this grain's pending request before returning them to the proxy.
(function connect() {
    const url = new URL('/_sandstorm/websocket', location.href);
    url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const socket = new WebSocket(url);
    let pending;
    function reply(event) {
        if (event.source === window.parent && pending !== undefined && event.data?.rpcId === pending) {
            socket.send(JSON.stringify(event.data));
            pending = undefined;
        }
    }
    socket.onmessage = event => {
        const message = JSON.parse(event.data);
        pending = message.powerboxRequest.rpcId;
        window.parent.postMessage(message, '*');
    };
    window.addEventListener('message', reply);
    socket.onclose = () => {
        window.removeEventListener('message', reply);
        setTimeout(connect, 1000);
    };
})();
