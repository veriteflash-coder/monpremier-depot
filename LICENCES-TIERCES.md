# Les licences des travaux d'autres auteurs

La Fabrique à Shorts s'appuie sur le travail d'autres personnes. Voici ce que le kit contient d'elles, et ce qu'il
installe sur ton ordinateur.

## Dans le kit

### Le moteur de Mr omi : « claude-animated-shorts » (licence MIT)

Le moteur Toon 3D reprend et modifie le code de Mr omi (dépôt `github.com/mromidev/claude-animated-shorts`) : le dessin
des personnages, les contours, le flou de profondeur, l'étalonnage, les matériaux peints, une partie du son. Les fichiers
qui viennent de lui sont surtout dans `moteur/src/coeur/` ; les modifications de la Fabrique y sont marquées
« [Fabrique à Shorts] ». Sa licence, telle quelle :

```
MIT License

Copyright (c) 2026 Mr omi

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files
(the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify,
merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR
IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

(Le même texte est dans `moteur/LICENSE-mromi.txt`.)

## Installé sur ton ordinateur par `/installer`

Ces logiciels ne sont pas dans le kit : ils sont téléchargés depuis leurs sources officielles (`npm install`,
`npx playwright install chromium`), chacun sous sa licence.

| Logiciel | Version | Licence | Ce qu'il fait |
|---|---|---|---|
| three.js | 0.186.1 | MIT | Le monde en 3D |
| postprocessing | 6.39.5 | Zlib | Les effets de l'image (lumière, flou) |
| Playwright et Chromium | 1.64.1 | Apache-2.0 (Chromium : licences BSD et autres) | Le navigateur qui rend les images |
| ffmpeg-static (ffmpeg) | 5.3.0 | GPL-3.0 ou plus récente | L'assemblage de la vidéo et du son |
| esbuild | 0.28.2 | MIT | La construction de la page de rendu |

## Les services et les polices

- **ElevenLabs** fait la voix off avec ton compte et ta clé : son usage suit les conditions d'ElevenLabs et ton offre
  (une offre payante est nécessaire pour monétiser les vidéos).
- **Le panneau** charge les polices Fredoka et Nunito depuis Google Fonts (licence SIL Open Font License) quand
  l'ordinateur est en ligne ; sinon, il prend les polices du système.
- Les **musiques et bruitages** sont composés et synthétisés par le kit lui-même, à chaque vidéo : aucun fichier son
  d'un tiers, aucun droit d'auteur à payer.
- Les **décors, objets, personnages et effets** de la bibliothèque sont dessinés en code par la Fabrique (en partie avec
  les outils de Mr omi) : aucun modèle 3D ni image d'un tiers.
