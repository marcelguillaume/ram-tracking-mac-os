# Ma RAM

Petite app native pour macOS qui montre la consommation de mémoire depuis la barre de menus.

- **Barre de menus** : un anneau qui se remplit, avec le pourcentage utilisé. Il se colore quand macOS signale un manque de mémoire.
- **Panneau** : un verdict en clair, la mémoire disponible, sa répartition (apps, macOS, compressée, cache, libre) et la courbe des 10 dernières minutes.
- **Apps les plus gourmandes** : tous les processus d'une même app sont regroupés. Au survol, un bouton permet de quitter les apps classiques.
- **Ouverture au démarrage** en option.

Tout reste sur le Mac : l'app n'envoie aucune donnée.

## Installer

Il faut macOS 14 ou plus récent.

### Compiler soi-même

Les outils en ligne de commande suffisent (`xcode-select --install`), pas besoin de Xcode complet.

```bash
./build.sh
```

Glisser ensuite `Ma RAM.app` dans Applications.

### Télécharger une version compilée

Chaque push est compilé par GitHub Actions. Dans l'onglet **Actions**, ouvrir la dernière compilation réussie et télécharger `Ma-RAM` (il faut être connecté à GitHub).

L'app n'est pas signée avec un compte développeur Apple : macOS bloque donc le premier lancement. Pour l'autoriser, aller dans Réglages Système > Confidentialité et sécurité.

## Comment c'est mesuré

- La mémoire utilisée additionne apps, mémoire réservée par macOS et mémoire compressée, comme dans le Moniteur d'activité.
- Le verdict suit le niveau de pression mémoire calculé par macOS, pas le pourcentage.
- macOS ne laisse pas lire la mémoire de certains processus système : ils comptent dans le total, mais pas dans la liste des apps.

## Développement

```bash
# Afficher les mesures dans le terminal
"Ma RAM.app/Contents/MacOS/MaRAM" --print

# Dessiner le panneau dans une image (options : --dark, --warning)
"Ma RAM.app/Contents/MacOS/MaRAM" --preview apercu.png
```
