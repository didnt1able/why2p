# Addressbook<no value>

The **Addressbook** screen manages human-readable `.i2p` domains mapped to Base64/Base32 destinations inside `~/.local/share/i2pd-desktop/i2pd/hosts.txt` and `addressbook/`.

![I2P Desktop Addressbook screen](/images/screenshots/addressbook.webp)

## Managing Hostnames & Subscriptions

- **Search & inspect hosts (`/v1/addressbook`):** Filter known `.i2p` hostnames and inspect or copy their `.b32.i2p` addresses.
- **Add & delete entries:** Add custom host mappings or remove unwanted entries directly from the UI without hand-editing `hosts.txt`.
- **Jump services & address helper:** `httpproxy.addresshelper = true` is enabled by default so jump-service links encountered in your I2P browser can register new `.i2p` hosts cleanly.
- **Default subscriptions (`/v1/addressbook/subscriptions`):** Ships preconfigured with `reg.i2p`, `identiguy.i2p`, and `stats.i2p` subscription feeds plus the default `shx5vq...b32.i2p/hosts.txt` bootstrap URL.
