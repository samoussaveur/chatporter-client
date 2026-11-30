# Guide ChatPorter

ChatPorter associe la messagerie Twake Chat fondée sur Matrix à la gestion des demandes de brancardage. Le client Flutter communique avec un service Rust, Axum et PostgreSQL distinct. Cette version alpha est destinée aux essais avec des données fictives.

## Parcours

| Fonction | Accès et comportement |
| --- | --- |
| Messagerie | Les conversations et salons utilisent le socle Twake. La recherche et l’onglet Contacts donnent accès aux comptes autorisés, y compris hors ligne. |
| Nouvelle demande | Transfert inter-service, transport de prélèvement, transport de matériel médical ou aide au transfert. Transport immédiat par défaut et récapitulatif avant l’envoi. |
| Identification patient | Obligatoire pour les transferts et aides au transfert, facultative pour les prélèvements et le matériel. Nom d’usage, IPP et INS facultatifs. |
| Destinations | Une demande de prélèvement peut avoir un lieu de départ et plusieurs destinations ordonnées. Une seule affectation et une seule clôture. |
| Suivi | Quatre états, échanges associés et référence stable de forme BR-HpC-{numéro}-JJ-MM-AAAA. Le numéro peut dépasser trois chiffres. |
| Archives | Lecture seule jusqu’à la réouverture. Regroupement par jour, semaine, mois ou année. |
| Activité de brancardage | Dans Réglages pour Admins et Régulateurs. Graphiques et délais collectifs, filtres temporels et géographiques, export CSV et impression PDF dans le navigateur. |
| Administration | Dans Réglages pour les Admins. Rôles, utilisateurs, journal et état du service. Le cycle de vie des comptes requiert un Synapse dédié configuré côté service. |

Sur grand écran, Activité et Administration occupent la largeur de la fenêtre. Sur écran étroit, leur contenu s’organise en une colonne.

### Portée et filtres dans Brancardage

**Toutes les demandes** est la vue initiale. En **Mes demandes**, un compte standard retrouve ses créations. Les Brancardiers, Régulateurs et Admins voient leurs créations et leurs affectations actives, avec une seule ligne par demande. Les trois états actifs sont sélectionnés par défaut et le filtre Archivé affiche les créations clôturées du compte.

Dans **Toutes les demandes**, le bouton **Filtres** combine origine, destination, type, délai et période avec l’état et la recherche. Les transports programmés peuvent être triés par rendez-vous. La période utilise la date de création pour les demandes actives et la date de clôture pour les archives. Chaque critère peut être retiré depuis la liste.

Dans le détail d’une demande, **Créée par** affiche le nom du créateur. Cliquez sur ce nom pour consulter son profil Matrix en lecture seule. La fermeture du profil ramène à la demande.

### Droits

- Les utilisateurs authentifiés peuvent consulter les demandes et participer aux échanges des demandes actives.
- Les Brancardiers, Régulateurs et Admins peuvent prendre une demande non affectée et rouvrir une archive. La mise en attente d’instruction exige un message et conserve l’affectation. Seule la personne affectée peut reprendre ou clôturer une demande déjà affectée.
- La personne affectée, un Régulateur ou un Admin peut retirer une affectation active. Une clôture exige un motif et, en l’absence d’affectation, une explication.
- Les Admins et Régulateurs peuvent supprimer définitivement une demande après deux confirmations. Le service contrôle les droits et conserve une trace d’audit minimale.

## Construire et tester

Le fork utilise la base Twake Chat **2.25.0**. Suivre la [documentation de compilation Twake](README.md) pour le SDK et la génération du code. Configurer une [instance dédiée du service](https://github.com/samoussaveur/chatporter-service).

| Option de compilation Flutter | Effet |
| --- | --- |
| CHATPORTER_API_URL | URL du service ChatPorter. |
| CHATPORTER_CONTACTS_ENABLED=true | Active la solution de repli ChatPorter pour les contacts personnels. |
| CHATPORTER_DEFER_DEVICE_VERIFICATION=true | Ouvre l’application directement après connexion en démonstration. Les clés peuvent être nécessaires pour récupérer l’historique chiffré. |

    flutter pub get --enforce-lockfile
    flutter test --concurrency=1 --dart-define=CHATPORTER_CONTACTS_ENABLED=true test/modules/brancardage test/modules/directory test/modules/contacts
    flutter analyze lib/modules/brancardage lib/modules/activity lib/modules/administration lib/modules/directory

Le catalogue public contient des lieux inventés. Les demandes et leurs échanges sont stockés dans PostgreSQL, séparément des conversations Matrix chiffrées de bout en bout. Les adaptateurs HL7 v2.6 et FHIR R4 du service sont testables sur données fictives. Le raccordement à un SIH et le préremplissage restent à réaliser.
