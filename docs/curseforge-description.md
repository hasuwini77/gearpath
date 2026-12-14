# CurseForge description

Paste each block into the project description (Markdown editor). English first, French under it.

## English

```markdown
# GearPath

**You hit 60 and every guide gives you a list of forty items. GearPath reads what you already own and tells you the next thing to do.**

Made for WoW Forever, in English and French. The lists cover the **Horde Shaman** for now: Restoration, Enhancement and Elemental. Other classes are one data file each and will follow.

**At a glance**

- **Next step**: one line at the top of the window, such as "Run Dire Maul", with the pieces that run gives. Hover a piece to see it.
- **Easiest first**: quests in the world, then dungeons from the lowest to the highest, then crafted and auction house pieces, then the long quest lines and reputations.
- **It knows what you own**: pieces you wear, carry or keep in the bank are ticked on their own. The bank is read when you open it.
- **Your spec, or the one you plan**: the list opens on the spec of your talents and follows a dual spec switch. Click another spec to see what to farm for it with the gear you already have.
- **Three lists per spec**: Pre-raid, PvP and Raid.
- **Best or Fast**: aim for the strongest piece of each slot, or for the easiest good one.
- **Something to wear meanwhile**: when the best piece is a long grind, the list adds an easier one for the same slot.

## Open it

Type `/gearpath` (or `/gpath`), or click the minimap button. `/gearpath next` says the next step in chat.

Click a row to tick a piece yourself, for one that sits on an alt or in the mail. Shift-click links it in chat.

## Where the lists come from

Every item is checked against Wowhead's Forever tooltips. The picks come from published Forever guides, which disagree with each other and change often. The date of the last check shows at the bottom of the window, and the repository says what was verified and what was not.

The Raid list only holds the access to Onyxia's Lair for now. Raid loot comes next.

## Report a wrong list

Type `/gearpath debug`, then `/reload`, and attach `WTF/Account/<account>/SavedVariables/GearPath.lua` to an issue on GitHub. The file holds your class, level, talent points per tree and the list pieces you own. Nothing else.

Free and open source (MIT). Made by a player of the guild Team Baguette.
```

## French

```markdown
# GearPath (français)

**Tu arrives 60 et chaque guide te donne une liste de quarante objets. GearPath regarde ce que tu as déjà et te dit quoi faire ensuite.**

Fait pour WoW Forever, en français et en anglais. Les listes couvrent le **Chaman Horde** pour l'instant : Restauration, Amélioration et Élémentaire. Les autres classes tiennent en un fichier chacune et suivront.

**En bref**

- **Prochaine étape** : une ligne en haut de la fenêtre, par exemple « Fais Hache-Tripes », avec les pièces à y prendre. Survole une pièce pour la voir.
- **Du plus facile au plus dur** : les quêtes dans le monde, puis les donjons du plus bas au plus haut, puis l'artisanat et l'hôtel des ventes, puis les longues suites de quêtes et les réputations.
- **Il sait ce que tu as** : les pièces portées, dans tes sacs ou à la banque sont cochées toutes seules. La banque est lue quand tu l'ouvres.
- **Ta spé, ou celle que tu prépares** : la liste s'ouvre sur la spé de tes talents et suit le changement de double spé. Clique une autre spé pour voir quoi farmer pour elle avec ce que tu as déjà.
- **Trois listes par spé** : Pré-raid, JcJ et Raid.
- **Meilleur ou Rapide** : vise la pièce la plus forte de chaque emplacement, ou la bonne pièce la plus facile.
- **De quoi t'équiper en attendant** : quand la meilleure pièce demande un long farm, la liste ajoute une pièce plus simple pour le même emplacement.

## L'ouvrir

Tape `/gearpath` (ou `/gpath`), ou clique le bouton de la minicarte. `/gearpath next` dit la prochaine étape dans le chat.

Clique une ligne pour cocher une pièce toi-même, si elle est sur un reroll ou au courrier. Maj-clic la met en lien dans le chat.

## D'où viennent les listes

Chaque objet est vérifié sur les infobulles Forever de Wowhead. Les choix viennent des guides Forever publiés, qui ne sont pas d'accord entre eux et changent souvent. La date de la dernière vérification est en bas de la fenêtre.

La liste Raid ne contient que l'accès au repaire d'Onyxia pour l'instant. Le butin de raid vient ensuite.

Gratuit et open source (MIT). Fait par un joueur de la guilde Team Baguette.
```
