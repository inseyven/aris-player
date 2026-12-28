# Using add-ons

An add-on gives Aris catalogs, pages, links, subtitles or pages to read. Aris
draws it all; the add-on only brings the data. **Aris recommends none**: you
decide which you use, and answer for what you watch with them.

## Adding one

![The Add-ons page](../img/en/addons.webp)

| You have | Do |
|---|---|
| An address that ends in `/manifest.json` | *Add-ons*, paste it at the top and *Add* |
| An `.arise` file | Double-click it, or *From a file…* |
| A folder you are writing | *From a folder…* |
| The copy of your add-ons | *Import…* |

Before adding an `.arise` add-on, Aris shows the addresses it connects to. If it
asks for “any website” and you cannot tell why, do not add it.

## Add-ons made for Stremio

Most of them work in Aris, because they speak the same format.

1. Copy the add-on's address. It ends in `/manifest.json`, for example
   `https://my-addon.example/manifest.json`.
2. If the add-on is set up on its website, do that there first and copy the
   address it gives you: your settings are inside it.
3. In Aris, open *Add-ons*, paste it and choose *Add*.

If you have your collection exported to a file, *Import…* reads all of it.

> The address of an add-on you have set up may carry your keys. Treat it as a
> password: do not post it, or let it show in a screenshot.

Stremio is a trademark of Smart Code OOD. Aris Player is not affiliated with
them or endorsed by them.

## Keeping them in order

- The switch on its ticket turns it **off** without removing it. *In Discover*
  says whether its catalogs show there.
- Its “…” menu sets it up, marks it **NSFW** or takes it away.
- What is marked NSFW does not show until you press that button, and hides again
  when Aris closes.
- *Export…* keeps a copy. It may carry keys too.

## What an add-on can see

- **`.arise`**: it runs closed off inside Aris. It sees none of your files or
  other add-ons, and reaches only the addresses it showed.
- **By address**: it is a service on the internet. It knows what you search and
  open with it, and your IP address, as any website does.

Do you want to make one? Go on to [Your first add-on](first-addon.md).
