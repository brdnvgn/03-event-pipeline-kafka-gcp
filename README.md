# Projet 03 — Pipeline d'événements temps réel sur GCP

> **Outils croisés :** Kafka · Google Cloud Platform · Terraform · Prometheus

## Objectif

Mettre en place un **pipeline d'événements en streaming** avec **Apache Kafka** :
un producteur émet des événements (ex. clics / capteurs IoT), un consommateur les traite,
le tout tournant sur **Google Cloud Platform (GKE)**, avec l'infra provisionnée par
**Terraform** et supervisée par **Prometheus**.

Objectif pédagogique : comprendre les **architectures orientées événements** (event-driven),
le vocabulaire Kafka (topics, partitions, consumer groups) et l'exploitation cloud.

## Ce que tu vas apprendre

| Outil          | Notions abordées |
|----------------|------------------|
| **Kafka**      | Brokers, topics, partitions, producers/consumers, consumer groups, offsets, rétention |
| **GCP**        | Projet, GKE (Kubernetes managé), IAM, Service Account, `gcloud`, Artifact Registry |
| **Terraform**  | Provider `google`, provisionnement d'un cluster GKE, réseau, gestion d'état sur GCS |
| **Prometheus** | Scraping du JMX Exporter de Kafka, métriques de lag consommateur, dashboards |

## Architecture

```
   ┌──────────────┐        ┌───────────────── GKE (GCP) ─────────────────┐
   │  Producteur  │ ─────► │  Kafka (topic "events", N partitions)         │
   │ (événements) │        │        │                                       │
   └──────────────┘        │        ▼                                       │
                           │   Consumer group ─► traitement ─► (PostgreSQL/ │
                           │                                    BigQuery)   │
                           │                                                │
                           │   JMX Exporter ──scrape──► Prometheus          │
                           └───────────────────────────────────────────────┘
     Infra (cluster, réseau, registre) décrite en Terraform, état dans un bucket GCS.
```

## Prérequis

- Un **compte GCP** avec crédits gratuits ([cloud.google.com/free](https://cloud.google.com/free))
- **gcloud CLI** installé et authentifié
- **Terraform** installé
- **kubectl** + **Helm** (pour installer Kafka via un chart, ex. Bitnami)
- Un **Service Account GCP** avec les droits pour créer un cluster GKE

## Étapes du projet

1. **Créer le projet GCP** et activer les APIs (`container.googleapis.com`, `artifactregistry.googleapis.com`).
2. **Provisionner GKE avec Terraform** : cluster + node pool + réseau, état stocké dans un bucket **GCS**.
3. **Déployer Kafka sur GKE** (chart Helm Bitnami Kafka, ou Strimzi Operator pour aller plus loin).
4. **Écrire le producteur** : envoie des messages JSON dans le topic `events` (librairie
   `kafka-python`, `confluent-kafka`, ou `kafkajs`).
5. **Écrire le consommateur** : lit le topic, agrège/transforme, écrit le résultat (log,
   PostgreSQL, ou BigQuery).
6. **Installer Prometheus** + le **JMX Exporter** de Kafka pour suivre le débit et surtout
   le **consumer lag** (retard de consommation).
7. **Tester la scalabilité** : augmenter le nombre de partitions et de consommateurs, observer
   le rééquilibrage (rebalancing).

## Arborescence cible

```
03-event-pipeline-kafka-gcp/
├── terraform/
│   ├── main.tf            # cluster GKE, node pool, réseau
│   ├── variables.tf
│   ├── outputs.tf
│   └── backend.tf         # état dans un bucket GCS
├── producer/             # code + Dockerfile
├── consumer/             # code + Dockerfile
└── monitoring/
    └── kafka-jmx-exporter.yaml
```

## Concepts Kafka clés à maîtriser

- **Topic / Partition** : unité de parallélisme et d'ordre. L'ordre est garanti *par partition*.
- **Consumer group** : plusieurs consommateurs se partagent les partitions d'un topic.
- **Offset** : position de lecture ; permet le rejeu (replay) des événements.
- **Lag** : différence entre le dernier message produit et le dernier consommé → métrique santé n°1.

## Extensions possibles

- Remplacer/comparer avec **Pub/Sub** (le service managé équivalent de GCP).
- Ajouter **Kafka Connect** pour ingérer/exporter vers PostgreSQL automatiquement.
- Ajouter **Grafana** avec un dashboard Kafka prêt à l'emploi.
- Comparer avec **RabbitMQ** (voir projet 05).

## Critères de réussite

- [ ] Le cluster GKE est créé/détruit uniquement via Terraform.
- [ ] Les messages produits sont bien consommés (bout en bout).
- [ ] Prometheus affiche le débit et le consumer lag.
- [ ] Ajouter un consommateur au groupe redistribue les partitions.

## ⚠️ Coûts

GKE et les VM Kafka **consomment des crédits**. Utilise de petites machines (`e2-small`),
un cluster à 1-2 nœuds, et **`terraform destroy` après chaque session**.
