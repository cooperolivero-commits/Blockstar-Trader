# Co-op: playing together for free

Blockstar Trader has online co-op for up to 4 players. It uses Godot's built-in networking, so there is
no server to pay for: one player hosts from their own computer and the others join them.
It works between Mac and Windows.

## One-time setup (both players)

1. Install **Tailscale** (free): https://tailscale.com/download. It works on Mac and Windows.
2. Sign in. Either sign in to the **same Tailscale account**, or have the host invite the other player
   to their tailnet (Tailscale admin console → Users → Invite, or share the host's machine).
3. Make sure both of you have the **same version of the game** (pull the latest from GitHub).
   If the versions don't match, the game says so instead of connecting.

## Each time you play

**Host**

1. Make sure Tailscale is running and signed in.
2. Open the game, press **Co-op**, type your name, then press **Host game**.
   This continues your saved game, or starts a new one if you have none.
   You can also host from the in-game **Menu → Co-op**.
3. The first time, your computer may ask whether the game can accept incoming connections. Say **Allow**.
4. You get a **room code** (5 letters and numbers, like `KQ7XB`). It is shown when you start hosting,
   under the radar, and in **Menu → Co-op** (with a Copy button). Send it to the other player.

**Guest**

1. Make sure Tailscale is running and signed in.
2. Open the game, press **Co-op**, type your name and the room code, then press **Join game**.
3. You arrive in the host's galaxy as a separate co-op pilot. Your own solo save is not touched;
   your co-op pilot is saved separately (one per host galaxy) and is there again next time you join.

The room code is just the host's Tailscale address written in letters. No server is involved, so it
stays free, but it also means both of you still need Tailscale. The code stays the same every time
you host from the same computer. You can still type a full address (like `100.101.102.103`) instead.

On the same Wi-Fi you don't need Tailscale: with it turned off, the host gets a 4-letter code that works at home.
Without Tailscale over the internet, the host would need to forward UDP port **24750** on their router.

## What is shared

- **The galaxy.** Everyone plays in the host's galaxy: same stars, planets, cities and markets.
- **Space.** You see each other's ships with name tags (green) and on the radar, in the same star system.
  Pirates, police and traders are shared: everyone sees and fights the same ships. Whoever makes the kill
  gets the bounty; a job target still counts for the player whose job it is.
- **Cities.** In the same city or station you see each other walking (with the same animations and gear),
  driving skimmers, and flying or parked ships, and you see each other's blaster fire.
- **Where everyone is.** The list under the radar shows where each player is.

## What is not shared (yet)

- Each player has their own credits, cargo, ship, upgrades, karma, jobs and save.
- Fights on the ground: each player's city has its own people, guards and enemies.
  You can see each other shoot, but you can't damage each other's enemies on the ground.
- Random space events (distress calls, merchants, derelicts) are personal.
- Opening a menu still pauses your own game. If the player running the space AI (usually the host)
  has a menu open, the AI ships in that system pause too.

## How it works (for code changes)

- `scripts/net.gd` (autoload `Net`): connecting, the handshake, and every network message.
- `scripts/coop.gd` (`main.coop`): sends your position/pose and shows the other players.
- `scripts/space.gd`: in a star system the pilot with the lowest network id who is flying there runs the
  AI ships and sends snapshots 10 times a second; the others mirror them. Hits are sent to that pilot,
  kills are announced to everyone. When that pilot leaves, the ships are handed to the next one.
- Bump `Net.PROTO` whenever the network messages change, so old and new builds refuse to connect.
