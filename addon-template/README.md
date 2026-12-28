# Aris Estrenos — sell your films from your own add-on

This is a small web service you run on **your own Cloudflare account**. It
puts your films in Aris with a box office (premiere tickets, rentals,
purchases, tips) and gives you **Studio** inside Aris: your sales, who watches
and how far, and the controls to sell.

Nothing goes through Aris:

| Who | Does what |
|---|---|
| **You** | The rights to your films, your prices, your terms of sale |
| **Paddle** | The checkout, the VAT of every country, receipts, refunds and your payouts (it sells for you, as merchant of record) |
| **Mux** | Stores and streams your films; every link is signed and expires |
| **This add-on** | Connects them, on your Cloudflare account (free plan is enough to start) |
| **Aris** | Shows your films and plays them. Takes nothing, receives nothing |

## 1. Put it online (about 10 minutes)

You need [Node.js](https://nodejs.org) and a free [Cloudflare](https://dash.cloudflare.com/sign-up) account.

```sh
npm install
npx wrangler login
npx wrangler d1 create aris-estrenos      # copy the database_id it prints into wrangler.toml
npx wrangler secret put ADMIN_PASSWORD    # your admin page's password: a long one
npx wrangler deploy
```

In `wrangler.toml`, set `STUDIO_NAME` to the name viewers see as the seller,
and `CURRENCY` to the currency of your prices. Deploy again after changing it.

Wrangler prints your add-on's address, like
`https://aris-estrenos.<you>.workers.dev`. Open `/admin` there and sign in.

**Use your own domain** (Workers › your Worker › Settings › Domains), for
example `films.yourstudio.com`. The address is how Aris knows your add-on: with
a domain of your own you can move to any other host later and nobody notices.

Until Paddle is connected, the box office uses a **test checkout without
money**, so you can try everything first.

## 2. Payments: Paddle

1. Make a [Paddle sandbox](https://sandbox-login.paddle.com/signup) account to
   try it (and a live one when you are ready to sell; Paddle checks your
   business and your website first).
2. **Developer tools › Authentication**: make an API key and a client-side token.
3. **Checkout › Checkout settings › Default payment link**:
   `https://<your add-on>/pay`
4. **Developer tools › Notifications › New destination**:
   `https://<your add-on>/paddle/webhook`, with the event
   `transaction.completed`. Copy its secret key.
5. Give them to your add-on:

```sh
npx wrangler secret put PADDLE_API_KEY
npx wrangler secret put PADDLE_CLIENT_TOKEN
npx wrangler secret put PADDLE_WEBHOOK_SECRET
```

When you go live: make the same three in your live Paddle account, set
`PADDLE_ENV = "live"` in `wrangler.toml` and deploy.

Paddle charges 5 % + 0,50 $ per sale and pays you out every month. A 6 € ticket
bought in Spain leaves you about 4 € after VAT, Paddle and one view on Mux.

## 3. Video: Mux

1. A [Mux](https://dashboard.mux.com/signup) account.
2. **Settings › Signing keys**: make one (for video). Keep its id and its
   private key.
3. **Settings › Access tokens**: one with *Mux Video* read and write, to upload
   from your admin page.

```sh
npx wrangler secret put MUX_SIGNING_KEY_ID
npx wrangler secret put MUX_SIGNING_KEY
npx wrangler secret put MUX_TOKEN_ID
npx wrangler secret put MUX_TOKEN_SECRET
```

A two-hour film costs about 0,34 $ a month to keep and 0,11 $ per full view;
Mux's first 100 000 minutes a month (about 890 views) are free.

## 4. Your films

On `/admin`: **New film**, its details and pictures, then its video (upload
it to Mux from there, or paste a Mux playback id). Set how it is sold, tick
*Published*, save. Prices and premieres can also be changed later from Studio
in Aris.

To add your films to Aris yourself: *Manage add-ons › Add* with
`https://<your add-on>/manifest.json`. Share the same address with your
audience.

## 5. Studio in Aris

On `/admin`, **Link a device**: open the link on the computer where you use
Aris, or paste it in Aris under Studio › This computer (Studio shows in the
sidebar once a device is linked, or from Settings › General › Show Studio in
the sidebar, which also has an example studio to look around first). Each
device gets its own key, kept in that system's credential store. Lost a
computer? **Take away** its key here; the others keep working.

Uninstalling Aris loses nothing: your films are in Mux, your sales in Paddle,
everything else in this add-on. Link the new device again and it is all there.

## 6. Your data, and moving

- **Export everything** on `/admin` gives you one file with your films, sales,
  codes, figures and devices. **Import** it into a new deployment to move.
- If the address changes, write the new one under **Moving**: the old address
  then tells Aris where it went, and buyers keep their tickets.
- Forgot your admin password? Set `ADMIN_PASSWORD` again
  (`npx wrangler secret put ADMIN_PASSWORD`). Only you can: it lives in your
  Cloudflare account.

## What it keeps

- Your films and how you sell them.
- Each sale: its film, its price, what Paddle says it left you, the country of
  the bill, and the buyer's email **only as a hash** (to find a purchase again:
  *Recover my purchases* in Aris asks for the email and the order number).
- Viewing: one line per viewer, film and day (a random id Aris makes for your
  add-on alone), summed up every night and then deleted. Viewers can turn
  these events off in Aris.
- No IP addresses, no names, no cards.

## Before you sell: a checklist

- The rights to everything in your films (music, archive footage, actors).
- Your terms of sale, with the right of withdrawal: in the EU, someone who
  starts watching within 14 days loses it only if they agreed to that when
  paying. Put the address of your terms in each film (*Your terms of sale*).
- An age rating and content notes in each film's details.
- A full test with the sandbox: buy a ticket, watch it, refund it.

## The protocol

Aris reads the box office from each film's page (`meta.boxOffice`) and talks
to `/estrenos/*` and `/studio/*`. The whole protocol is in Aris's
`docs/addons.md`, under *Selling films*.

---

GPL-3.0-or-later. Running it on your own server does not oblige you to
publish your changes.
