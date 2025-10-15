#!/bin/bash
# infrastructure/scripts/deploy-core-services.sh
# Phase 1: Deploy core infrastructure components to Kubernetes

set -e

echo "🚀 DER Monitoring System - Core Infrastructure Deployment"
echo "=========================================================="        

# Set kubeconfig
export KUBECONFIG=/vagrant/.kube/config

# Add Helm repositories
echo "📦 Adding Helm repositories..."
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add jaegertracing https://jaegertracing.github.io/helm-charts  
helm repo update

# Create namespaces
echo "🏗️  Creating namespaces..."
kubectl create namespace kafka --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace database --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace der-system --dry-run=client -o yaml | kubectl apply -f -

# Deploy Kafka
echo "📨 Deploying Apache Kafka..."
helm upgrade --install kafka bitnami/kafka \
  --namespace kafka \
  --set replicaCount=3 \
  --set persistence.enabled=true \
  --set persistence.size=10Gi \
  --set logRetentionHours=24 \
  --set defaultReplicationFactor=2 \
  --set offsetsTopicReplicationFactor=2 \
  --set transactionStateLogReplicationFactor=2 \
  --set externalAccess.enabled=true \
  --wait

# Deploy PostgreSQL with TimescaleDB
echo "🗄️  Deploying PostgreSQL with TimescaleDB..."
helm upgrade --install postgresql bitnami/postgresql \
  --namespace database \
  --set auth.postgresPassword=dermonitor123 \
  --set auth.database=dermonitoring \
  --set primary.persistence.enabled=true \
  --set primary.persistence.size=20Gi \
  --set image.tag=15-debian-11 \
  --wait

# Enable TimescaleDB extension
echo "⏱️  Enabling TimescaleDB extension..."
kubectl exec -it -n database postgresql-0 -- \
  psql -U postgres -d dermonitoring -c "CREATE EXTENSION IF NOT EXISTS timescaledb;"

# Deploy Redis
echo "💾 Deploying Redis..."
helm upgrade --install redis bitnami/redis \
  --namespace database \
  --set auth.password=redis123 \
  --set master.persistence.enabled=true \
  --set master.persistence.size=8Gi \
  --set replica.replicaCount=2 \
  --wait

# Deploy Prometheus
echo "📊 Deploying Prometheus..."
helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --set prometheus.prometheusSpec.retention=7d \
  --set prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage=20Gi \
  --set grafana.adminPassword=admin123 \
  --set grafana.service.type=LoadBalancer \
  --wait

# Deploy Jaeger for distributed tracing
echo "🔍 Deploying Jaeger..."
helm upgrade --install jaeger jaegertracing/jaeger \
  --namespace monitoring \
  --set provisionDataStore.cassandra=false \
  --set allInOne.enabled=true \
  --set storage.type=memory \
  --set query.service.type=LoadBalancer \
  --wait

# Deploy OpenTelemetry Collector
echo "📡 Deploying OpenTelemetry Collector..."
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: otel-collector-config
  namespace: monitoring
data:
  otel-collector-config.yaml: |
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
          http:
            endpoint: 0.0.0.0:4318
    processors:
      batch:
    exporters:
      logging:
        loglevel: debug
      jaeger:
        endpoint: jaeger-collector.monitoring.svc.cluster.local:14250    
        tls:
          insecure: true
      prometheus:
        endpoint: 0.0.0.0:8889
    service:
      pipelines:
        traces:
          receivers: [otlp]
          processors: [batch]
          exporters: [logging, jaeger]
        metrics:
          receivers: [otlp]
          processors: [batch]
          exporters: [logging, prometheus]
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: otel-collector
  namespace: monitoring
spec:
  replicas: 1
  selector:
    matchLabels:
      app: otel-collector
  template:
    metadata:
      labels:
        app: otel-collector
    spec:
      containers:
      - name: otel-collector
        image: otel/opentelemetry-collector:0.91.0
        args: ["--config=/conf/otel-collector-config.yaml"]
        ports:
        - containerPort: 4317
          name: otlp-grpc
        - containerPort: 4318
          name: otlp-http
        - containerPort: 8889
          name: prometheus
        volumeMounts:
        - name: config
          mountPath: /conf
      volumes:
      - name: config
        configMap:
          name: otel-collector-config
---
apiVersion: v1
kind: Service
metadata:
  name: otel-collector
  namespace: monitoring
spec:
  selector:
    app: otel-collector
  ports:
  - name: otlp-grpc
    port: 4317
    targetPort: 4317
  - name: otlp-http
    port: 4318
    targetPort: 4318
  - name: prometheus
    port: 8889
    targetPort: 8889
EOF

# Display service information
echo ""
echo "✅ Infrastructure deployment complete!"
echo "=========================================================="        
echo ""
echo "📊 Access Points:"
echo ""
echo "Grafana Dashboard:"
GRAFANA_IP=$(kubectl get svc -n monitoring prometheus-grafana -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "  URL: http://${GRAFANA_IP}:3000"
echo "  Username: admin"
echo "  Password: admin123"
echo ""
echo "Jaeger UI:"
JAEGER_IP=$(kubectl get svc -n monitoring jaeger-query -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "  URL: http://${JAEGER_IP}:16686"
echo ""
echo "Kafka Bootstrap:"
echo "  Internal: kafka.kafka.svc.cluster.local:9092"
echo ""
echo "PostgreSQL:"
echo "  Host: postgresql.database.svc.cluster.local"
echo "  Port: 5432"
echo "  Database: dermonitoring"
echo "  Username: postgres"
echo "  Password: dermonitor123"
echo ""
echo "Redis:"
echo "  Host: redis-master.database.svc.cluster.local"
echo "  Port: 6379"
echo "  Password: redis123"
echo ""
echo "OpenTelemetry Collector:"
echo "  GRPC: otel-collector.monitoring.svc.cluster.local:4317"
echo "  HTTP: otel-collector.monitoring.svc.cluster.local:4318"
echo ""
echo "📝 Next Steps:"
echo "1. Access Grafana and explore the pre-configured Kubernetes dashboards"
echo "2. Test Kafka with: kubectl run kafka-test --rm -i --tty --image bitnami/kafka:latest -- kafka-console-producer.sh --broker-list kafka.kafka.svc.cluster.local:9092 --topic test"
echo "3. Verify PostgreSQL: kubectl exec -it -n database postgresql-0 -- psql -U postgres -d dermonitoring"
echo "4. Check Redis: kubectl exec -it -n database redis-master-0 -- redis-cli -a redis123 PING"
echo "5. Move to Phase 2: SCADA Data Ingestion"
echo ""
adeol@Adeolu:/mnt/c/Users/adeol/Desktop/DER Project$
