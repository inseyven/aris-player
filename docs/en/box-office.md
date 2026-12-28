# Your box office: sell your films from your own add-on

You can sell your films inside Aris with an add-on of yours: a premiere at a set
time, a rental, a purchase or a tip. **Aris charges nothing and receives
nothing.** The money goes from your audience to your payment platform, and from
there to you.

The template is in [`addon-template`](../../addon-template). It is a small web
service that you put on your own account.

## Who does what

| Part | Takes care of |
|---|---|
| You | The rights, the prices and the terms of sale |
| [Cloudflare](https://www.cloudflare.com) | Hosting your add-on and its admin page |
| [Paddle](https://www.paddle.com) | The payment, each country's VAT, receipts and refunds |
| [Mux](https://www.mux.com) | Keeping and streaming your videos with links that expire |
| Aris | Showing your box office and playing. It keeps nothing |

Paddle and Mux are what the template comes ready for. They have fees and terms of
their own: read them on their websites before setting prices.

## 1. Try it on your computer, with no money

With [Node.js](https://nodejs.org) 18 or later, in the `addon-template` folder:

1. Make a file `.dev.vars` with one line: `ADMIN_PASSWORD=whatever-you-like`.
2. Run `npm install`, then `npx wrangler dev --port 8787`.
3. Open `http://127.0.0.1:8787/admin` and sign in with that password.
4. Make a film with a direct link to a video, set its price and tick *Published*.
5. In Aris, *Add-ons*, add `http://127.0.0.1:8787/manifest.json`.

Buy a ticket: the payment is a test, and Aris says so. So far you have not opened
a single account.

## 2. Put it online

Make a Cloudflare account and follow step 1 of
[the template](../../addon-template/README.md). It is five commands.

**Use a domain of your own from the start**, like `films.yourstudio.com`. Aris
knows your add-on by its address: with your own domain you can move one day and
your audience will not notice.

## 3. Connect payments and video

The template says which keys to make in Paddle and in Mux and where they go.
Begin with Paddle's sandbox. For the real one, Paddle looks at your business and
your website first: allow some days.

## 4. Choose how it is sold

| Kind | What it is |
|---|---|
| Premiere | A ticket for a day and a time. It can be watched together, everyone at the same point |
| Rental | So many hours from the moment it is started |
| Purchase | For good |
| Tip | What each person likes, for a free film too |

For the press there are **screeners**: one link per person, which expires when
you say.

## 5. Studio

![Studio, with example sales](../img/en/studio.webp)

Studio is your office inside Aris: what you have earned, how many people watched
each film and how far, and your next premieres.

- **To look around**: *Settings › General › Show Studio in the sidebar*, and
  there *See an example*, with made-up figures.
- **For yours**: on your admin page, *Link a device*, and open the link on the
  computer where you use Aris.

## What a buyer sees

![The page of a film for sale](../img/en/box.webp)

They open your film, choose the ticket and pay in their browser. Back in Aris the
ticket is there, kept on their computer. On another one, *Recover my purchases*
brings it with their email and the order number.

Your add-on keeps no names, IP addresses or cards. The email stays only as a
fingerprint that cannot be read back. Each person can turn off your knowing how
far they watched.

## Before you sell for real

- [ ] You have the rights to everything: music, archive footage, performers.
- [ ] Your terms of sale are written. In the European Union there are 14 days to
      withdraw, unless the buyer agrees to lose them by starting to watch.
- [ ] Each film has its age rating.
- [ ] You have done a whole test purchase: pay, watch and refund.
- [ ] Someone who knows your country's taxes has seen how you will be paid.

This guide is not legal or tax advice.
