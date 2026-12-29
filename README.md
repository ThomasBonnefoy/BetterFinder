# BetterFinder

Un explorateur de fichiers pour macOS qui reprend les habitudes de l'Explorateur Windows, avec l'apparence de macOS.

L'idée de départ : garder les **lecteurs réseau toujours visibles dans la barre latérale**, même quand le VPN est coupé, ce que le Finder ne fait pas.

## Fonctions

- **Lecteurs réseau toujours visibles** : chaque lecteur garde sa place dans la barre latérale et montre son état (connecté, disponible, hors ligne). Il se reconnecte tout seul quand le serveur répond de nouveau, si l'option est cochée.
- **Arborescence dans la barre latérale** : chaque favori, lecteur ou volume se déplie pour montrer ses sous-dossiers ; l'option « Développer jusqu'au dossier ouvert » (menu Présentation) la fait suivre le dossier affiché
- **Favoris personnalisables** : ajoutez les dossiers de votre choix (bouton « + », clic droit, ou glisser-déposer), retirez-en et remettez-les dans l'ordre voulu
- **Vue « Ce Mac »** (l'équivalent de « Ce PC ») : favoris, disques avec leur espace libre, lecteurs réseau avec leur état
- **Onglets**, avec la barre d'onglets de macOS : `Cmd+T`, « Ouvrir dans un nouvel onglet » au clic droit ; des fichiers déposés sur un onglet vont dans son dossier, et maintenus un instant ils l'ouvrent, pour viser un sous-dossier
- Liste détaillée triable (nom, date de modification, type, taille), dossiers en premier, ou grille d'icônes (`Cmd+1`, `Cmd+2`)
- Couper, copier, coller, renommer, corbeille, nouveau dossier et nouveau document, avec annulation
- Nom déjà pris à la copie ou au déplacement : remplacer (l'ancien va à la corbeille), conserver les deux, fusionner les dossiers ou ignorer, avec « appliquer à tous » ; rien n'est écrasé sans le demander
- Glisser-déposer entre dossiers, fenêtres, onglets, barre latérale et Finder : déplacement dans le même disque, copie vers un autre (`Option` force la copie, `Cmd` le déplacement)
- Copies et déplacements avec leur progression dans une fenêtre et dans la barre d'état, et un bouton pour les arrêter
- Recherche par nom dans le dossier et ses sous-dossiers (`Cmd+F`), sans tenir compte des accents ni des majuscules
- Coup d'œil : `Espace` affiche un aperçu du fichier sélectionné
- **Infos Git** : dans un dépôt, la barre d'état montre la branche, les commits à envoyer ou à recevoir, le nombre de fichiers changés et le dernier commit ; un clic sur la branche permet d'en changer ; une lettre de couleur marque les fichiers modifiés, ajoutés ou non suivis
- **Corbeille** dans la barre latérale et dans « Ce Mac » : on y glisse des fichiers, on la vide avec confirmation. Pour en voir le contenu, macOS demande d'ajouter BetterFinder dans Réglages Système > Confidentialité et sécurité > Accès complet au disque
- Menu contextuel au clic droit, avec « Ouvrir avec » pour les fichiers comme pour les dossiers (les applications compatibles, « Toutes les applications » installées, ou « Autre… ») et « Ouvrir dans le terminal » sur tout dossier (Ghostty, iTerm, Warp ou Terminal, au choix dans les réglages)
- Barre d'adresse : fil d'Ariane cliquable, ou chemin à saisir (`Cmd+L`)
- Précédent, suivant, dossier parent, et balayage à deux doigts vers la droite ou la gauche sur le pavé tactile, n'importe où dans la fenêtre : les fichiers suivent les doigts, comme dans Safari et Chrome
- Raccourcis de l'Explorateur Windows adaptés au Mac
- **Barre d'outils personnalisable** : menu Présentation > « Personnaliser la barre d'outils… », Réglages > Barre d'outils ou clic droit sur un bouton, pour choisir ses boutons et leur ordre ; un bouton « Nouveau fichier » crée un document texte en un clic
- Panneau d'informations (`Option+P`) : aperçu Quick Look et détails de l'élément sélectionné ou du dossier affiché
- Clés USB, disques externes et images disque : éjection depuis la barre latérale ou « Ce Mac »
- Sections de la barre latérale réorganisables (glisser un titre, ou clic droit)
- Renommage par lot (numéroter, chercher et remplacer, préfixe et suffixe) avec aperçu
- Remettre un élément de la corbeille à sa place (via le Finder)
- Compresser en zip, sans le dossier `__MACOSX` des archives du Finder
- Propriétés (`Cmd+I`) avec la taille réelle d'un dossier, calculée en tâche de fond
- Extensions de nom de fichier affichables ou masquables (menu Présentation)
- **À la place du Finder pour les dossiers** : un dossier glissé sur l'icône du Dock et « Ouvrir avec » ouvrent BetterFinder ; un réglage (Réglages > Intégration) lui envoie aussi « Afficher dans le Finder » et, si macOS le permet (macOS 27 le refuse), le double-clic sur un dossier et `open <dossier>`. Un autre choisit où cela s'affiche : onglet affiché, nouvel onglet ou nouvelle fenêtre. Le Finder reste lancé pour le Bureau, le Dock et les boîtes Ouvrir et Enregistrer
- **Finder et corbeille du Dock** : deux réglages (Réglages > Intégration, désactivés par défaut) font ouvrir BetterFinder quand on clique sur l'icône du Finder ou sur la corbeille, tant qu'il est lancé. Un troisième, « N'avoir que cette icône dans le Dock », masque l'icône de BetterFinder et met son menu (fenêtres, favoris) sur le clic droit du Finder, que macOS garde toujours dans le Dock ; en échange, BetterFinder n'a plus de place dans Cmd+Tab, et Cmd+Q ferme ses fenêtres sans le quitter (« Quitter BetterFinder », dans ses menus, le quitte). macOS n'a pas de réglage pour cela : BetterFinder intercepte ces clics, ce qui demande de l'ajouter dans Réglages Système > Confidentialité et sécurité > Accessibilité. macOS ne donne pas de barre des menus à une app sans icône : BetterFinder dessine alors la sienne par-dessus celle de l'app d'avant
- **Ouvrir au démarrage du Mac** (Réglages > Général, désactivé par défaut) : BetterFinder se lance avec la session, sans ouvrir de fenêtre, et répond tout de suite aux clics du Dock. Sans icône à lui, macOS ne le rouvre pas de lui-même après un redémarrage. Il doit être dans le dossier Applications
- Réglages (`Cmd+,`) : ouverture au démarrage, page d'ouverture, présentation, fichiers masqués, extensions, barre d'outils, infos Git, terminal, Finder

La suite est décrite dans le [journal des modifications](CHANGELOG.md).

## Lecteurs réseau

Ajoutez un lecteur avec le bouton « + » de la section « Lecteurs réseau » ou avec `Cmd+K`, en donnant son adresse : `smb://serveur/partage`, `\\serveur\partage` ou simplement `serveur/partage`.

| Icône | État | Au clic |
|---|---|---|
| Disque relié, texte normal | Connecté | Ouvre le lecteur |
| Disque relié, texte grisé | Disponible : le serveur répond, le lecteur n'est pas monté | Connecte puis ouvre |
| Disque barré d'une croix | Hors ligne : le serveur est injoignable (VPN coupé) | Affiche la page du lecteur, avec « Réessayer » |

Le mot de passe est demandé par macOS à la première connexion et rangé dans le Trousseau. BetterFinder n'enregistre que le nom, l'adresse et le nom d'utilisateur, dans `~/Library/Application Support/BetterFinder/drives.json`.

## Raccourcis

| Action | Raccourci |
|---|---|
| Ouvrir | `Entrée` ou double-clic |
| Nouvel onglet | `Cmd+T` |
| Ouvrir dans un nouvel onglet | `Cmd+Entrée` ou `Cmd+double-clic` |
| Fermer l'onglet | `Cmd+W` |
| Onglet suivant, précédent | `Ctrl+Tab`, `Ctrl+Maj+Tab` |
| Onglet 1 à 8, dernier onglet | `Ctrl+1` à `Ctrl+8`, `Ctrl+9` |
| Onglet à gauche, à droite | `Cmd+Option+←`, `Cmd+Option+→` |
| Ouvrir un dossier dans un nouvel onglet à la souris | clic molette |
| Ce Mac | `Cmd+Maj+M` |
| Dossier précédent | `Retour arrière`, `Option+←` ou `Cmd+[` |
| Dossier suivant | `Option+→` ou `Cmd+]` |
| Précédent, suivant | balayage à deux doigts vers la droite, vers la gauche |
| Dossier parent | `Option+↑` ou `Cmd+↑` |
| Couper, copier, coller | `Cmd+X`, `Cmd+C`, `Cmd+V` |
| Renommer (plusieurs éléments : par lot) | `F2` |
| Mettre à la corbeille | `Suppr` ou `Cmd+Retour arrière` |
| Supprimer définitivement | `Maj+Suppr` ou `Cmd+Option+Retour arrière` |
| Nouveau dossier | `Cmd+Maj+N` |
| Annuler, rétablir | `Cmd+Z`, `Cmd+Maj+Z` |
| Copier le chemin d'accès | `Cmd+Maj+C` |
| Modifier l'adresse | `Cmd+L` |
| Rechercher | `Cmd+F` |
| Présentation détails, icônes | `Cmd+1`, `Cmd+2` |
| Coup d'œil | `Espace` ou `Cmd+Y` |
| Propriétés | `Cmd+I` ou `Option+Entrée` |
| Panneau d'informations | `Option+P` |
| Ouvrir dans le terminal | `Cmd+Option+T` |
| Ajouter un lecteur réseau | `Cmd+K` |
| Actualiser | `Cmd+R` ou `F5` |
| Afficher les fichiers masqués | `Cmd+Maj+.` |

## Compiler

Il faut macOS 26 ou plus récent et Xcode 26 ou plus récent (ou ses outils en ligne de commande).

```bash
swift test
```

```bash
scripts/bundle.sh
```

```bash
open dist/BetterFinder.app
```

L'app s'ouvre sur « Ce Mac ». Pour l'ouvrir directement dans un dossier :

```bash
open dist/BetterFinder.app --args -StartLocation ~/Documents
```

Pour l'installer dans `/Applications` :

```bash
scripts/install.sh
```

## Garder les autorisations entre deux installations

L'app n'a pas de signature de développeur Apple : signée « ad hoc », elle change de signature à chaque compilation et macOS oublie alors « Accès complet au disque ». `scripts/bundle.sh` utilise un certificat local nommé « BetterFinder Local » s'il est dans le trousseau de session, ce qui garde la signature stable. Pour le créer (une seule fois) : Trousseaux d'accès > Assistant de certification > Créer un certificat…, nom « BetterFinder Local », type « Signature de code ».

## Installer une version téléchargée

L'app n'est pas signée par un compte développeur Apple. Après avoir décompressé l'archive d'une release, macOS refuse de l'ouvrir tant que la quarantaine n'est pas levée :

```bash
xattr -dr com.apple.quarantine BetterFinder.app
```

## Organisation du code

- `Sources/BetterFinderCore` : la logique (lecture des dossiers, tri, historique de navigation, analyse des chemins, arborescence de la barre latérale, lecteurs réseau, opérations sur les fichiers), couverte par des tests.
- `Sources/BetterFinder` : l'interface (SwiftUI pour la fenêtre, AppKit pour la liste de fichiers).
- `scripts/` : construction du `.app`, installation, archive de release.
