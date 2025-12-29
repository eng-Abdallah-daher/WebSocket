
const WebSocket = require('ws');


const wss = new WebSocket.Server({ port: 3000 }, () => {
  console.log('any');
});

wss.on('connection', (ws) => {
  console.log('msg');


  ws.on('message', (message, isBinary) => {

    if (isBinary) {

      wss.clients.forEach((client) => {
        if (client !== ws && client.readyState === WebSocket.OPEN) {
          client.send(message, { binary: true });
        }
      });
      return;
    }


    const text = message.toString();
    let parsed;
    try {
      parsed = JSON.parse(text);
    } catch (e) {
      console.warn('json not parsed', text);
      return;
    }


    wss.clients.forEach((client) => {
      if (client.readyState !== WebSocket.OPEN) return;

      if (parsed.type === 'typing') {

        if (client !== ws) {
          client.send(text);
        }
      } else {

        client.send(text);
      }
    });
  });


  ws.on('close', () => {
    console.log('disconnected');
  });
});
