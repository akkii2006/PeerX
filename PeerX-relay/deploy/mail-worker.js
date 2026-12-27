// PeerX Mail: the Cloudflare Email Worker.
//
// Cloudflare receives every email for @peerx.win and runs this. It keeps
// nothing: the email goes straight to the PeerX server through the tunnel,
// which seals it to the owner's key at once (or forwards it).
//
// Settings (Worker > Settings > Variables and Secrets):
//   MAIL_SECRET  (Secret)  the value from the PeerX server's mail/in.secret
export default {
  async email(message, env) {
    const res = await fetch("https://relay.peerx.win/mail/in", {
      method: "POST",
      headers: {
        "x-mail-secret": env.MAIL_SECRET,
        "x-mail-from": message.from,
        "x-mail-to": message.to,
        "content-type": "message/rfc822",
      },
      body: message.raw,
    });
    // The server is down or busy: fail, so the sender's server tries again later.
    if (!res.ok) throw new Error(`PeerX Mail is unavailable (${res.status})`);
    const r = await res.json();
    if (r.reject) message.setReject(r.reject);
  },
};
