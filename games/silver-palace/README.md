# Silver Palace (Global)

The integration downloads, verifies, updates and launches the game directly
through the Silver Palace / Elementa launch API. It does not need the official
launcher or the game client before installation.

The game package is a split ZIP archive downloaded from the CDN. Files are
verified with MD5 and extracted from 7zip archives. 
The game is launched inside a Proton prefix created by lua-proton with the
launcher handoff (`-Key` plus the shared-memory JSON).

Engine preference and Proton settings are provided by lua-proton.

Artwork and screenshots © Elementa: [App Store icon](https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/ab/53/2d/ab532d4c-7950-9ce0-b6f6-2814953d8805/AppIcon-0-0-1x_U007emarketing-0-4-85-220.png/512x512bb.png),
PlayStation Store [cover](https://image.api.playstation.com/vulcan/ap/rnd/202612/0304/78d3c276d2fc2628345eabe794b8b0d1bbc4b196044a35ef.jpg),
[background](https://image.api.playstation.com/vulcan/ap/rnd/202610/3111/ed626b7f2d5c5e78c90854f813e96d3d5d14f7d4589b979c.png)
and screenshots [1](https://image.api.playstation.com/vulcan/ap/rnd/202612/0306/77151900c5f54e62a6995dcbe7b7cd8293522288760bf705.jpg),
[2](https://image.api.playstation.com/vulcan/ap/rnd/202610/3111/c567001827fc4709f28e0d5cc49597e2907aa0777b278493.jpg),
[3](https://image.api.playstation.com/vulcan/ap/rnd/202610/3111/44806bccdf0241fefad6f9eaef521c0b56812ed8d43068a0.jpg).

Integration: GPL-3.0-or-later. This work started from pull request #38 by
@elleqt and uses direct game download/launch support based on work from @catgirl.uwu
Generative AI was used to develop this integration.
For support, mention @elleqt in the [issue tracker](https://github.com/an-anime-team/game-integrations/issues).
