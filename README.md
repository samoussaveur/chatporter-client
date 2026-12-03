# Hporterchat Now · Client Flutter

Hporterchat Now réunit la messagerie interne Twake/Matrix et la gestion des demandes de brancardage hospitalier. Les équipes peuvent créer une demande, suivre sa prise en charge et retrouver son historique. Les régulateurs et administrateurs disposent de vues dédiées.

> **Alpha de démonstration. Utilisez uniquement des données fictives et des services de test isolés.**

## Ce que l’on peut essayer

- Créer une demande de transfert inter-service, de transport de prélèvement ou de matériel, ou d’aide au transfert.
- Prévoir plusieurs destinations pour un prélèvement dans une même demande.
- Prendre une demande en charge, demander une instruction, reprendre, clôturer ou consulter les archives selon ses droits.
- Retrouver les collègues dans l’annuaire et utiliser la messagerie Matrix.
- Consulter les indicateurs d’activité ou la console d’administration avec les habilitations requises.

## Les deux dépôts

| Dépôt | Rôle |
|---|---|
| [chatporter-client](https://github.com/samoussaveur/chatporter-client) | Interface Flutter et intégration du socle Twake/Matrix |
| [chatporter-service](https://github.com/samoussaveur/chatporter-service) | API Rust/Axum, PostgreSQL, droits métier et audit |

## Essayer la version web en recette

Prérequis : Flutter **3.38.9**, Chrome, Rust et `yq` pour la préparation web, une instance Matrix de test et le [service de brancardage](https://github.com/samoussaveur/chatporter-service). Suivez les instructions du service pour démarrer l’API avant le client. N’utilisez pas les comptes de production.

```bash
cp -n config.sample.json config.json
# Dans config.json, adaptez homeserver et default_homeserver à votre serveur Matrix de test.
flutter pub get --enforce-lockfile
dart run build_runner build --delete-conflicting-outputs
./scripts/prepare-web.sh
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8090 \
  --dart-define=CHATPORTER_API_URL=http://127.0.0.1:8092
```

Côté service, utilisez `CHATPORTER_WEB_ORIGIN=http://127.0.0.1:8090`. Si vous choisissez d’autres adresses, alignez l’origine autorisée et l’URL d’API sur celles de votre recette. Le démarrage de bout en bout reste à confirmer dans votre environnement.

## Tests métier

```bash
flutter test --concurrency=1 --dart-define=CHATPORTER_CONTACTS_ENABLED=true \
  test/modules/brancardage test/modules/directory test/modules/contacts
```

Voir [le guide métier et technique](CHATPORTER.md) pour les rôles, les filtres et les options de compilation. Pour signaler une anomalie, utilisez les [tickets du dépôt service](https://github.com/samoussaveur/chatporter-service/issues) et précisez le composant, la version et l’écran. N’ajoutez pas de données patient ou de secrets.

## Données et limites

La messagerie repose sur Matrix. Les demandes de brancardage et leurs échanges métier sont stockés par l’API dans PostgreSQL, séparément des conversations Matrix. Le raccordement au SIH n’est pas opérationnel dans cette alpha.

## Attribution et licence

Basé sur [Twake Chat de Linagora](https://github.com/linagora/twake-on-matrix). Voir la [documentation en amont](https://github.com/linagora/twake-on-matrix) pour les prérequis Android/Linux, le développement natif et Docker, et [le guide Weblate](docs/l10n_weblate_workflow.md) pour les traductions. L’application amont et ses liens de téléchargement ne sont pas des versions de Hporterchat Now. Voir la [licence AGPL-3.0](LICENSE).

<details>
<summary>Remerciements du projet amont</summary>

- <a href="https://github.com/krille-chan/fluffychat">FluffyChat</a> is the original repository of this project. A huge thanks to the upstream repository for their vital contributions, not only for this project but also for [Matrix SDK in Dart](https://github.com/famedly/matrix-dart-sdk)

- <a href="https://github.com/fabiyamada">Fabiyamada</a> is a graphics designer from Brasil and has made the fluffychat logo and the banner. Big thanks for her great designs.

- <a href="https://github.com/advocatux">Advocatux</a> has made the Spanish translation with great love and care. He always stands by my side and supports my work with great commitment.

- Thanks to MTRNord and Sorunome for developing.

- Also thanks to all translators and testers! With your help, fluffychat is now available in more than 12 languages.

- <a href="https://github.com/googlefonts/noto-emoji/">Noto Emoji Font</a> for the awesome emojis.

- <a href="https://github.com/madsrh/WoodenBeaver">WoodenBeaver</a> sound theme for the notification sound.

- The Matrix Foundation for making and maintaining the [emoji translations](https://github.com/matrix-org/matrix-doc/blob/main/data-definitions/sas-emoji.json) used for emoji verification, licensed Apache 2.0

</details>
