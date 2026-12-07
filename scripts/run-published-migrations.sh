#!/usr/bin/env bash
# Run the release-published migration image as a Kubernetes Job.
set -euo pipefail

IMAGE=""
CONTEXT=""
NAMESPACE="memoryhub-db"
DB_SECRET="memoryhub-pg-credentials"
DB_HOST="memoryhub-pg"
DB_PORT="5432"
IMAGE_PULL_SECRET=""
TIMEOUT="10m"
KUBE_CLI=""

usage() {
    cat <<'EOF'
Usage: run-published-migrations.sh --image <registry/image:tag-or-digest> --context <kube-context> [options]

Options:
  --context <kube-context>    Context passed to every oc/kubectl command
  --namespace <name>          Database namespace (default: memoryhub-db)
  --secret <name>             Secret with POSTGRES_USER, POSTGRES_PASSWORD,
                              and POSTGRES_DB (default: memoryhub-pg-credentials)
  --db-host <host>            PostgreSQL host (default: memoryhub-pg)
  --db-port <port>            PostgreSQL port (default: 5432)
  --image-pull-secret <name>  Pull Secret in the database namespace, if needed
  --timeout <duration>        Job completion timeout (default: 10m)
  --help                      Show this help

The database must be ready and the Secret must already exist. The generated
Job remains in the namespace so its logs can be inspected after completion.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --image)
            [[ $# -ge 2 ]] || { echo "--image requires a value" >&2; exit 2; }
            IMAGE="$2"
            shift 2
            ;;
        --context)
            [[ $# -ge 2 ]] || { echo "--context requires a value" >&2; exit 2; }
            CONTEXT="$2"
            shift 2
            ;;
        --namespace)
            [[ $# -ge 2 ]] || { echo "--namespace requires a value" >&2; exit 2; }
            NAMESPACE="$2"
            shift 2
            ;;
        --secret)
            [[ $# -ge 2 ]] || { echo "--secret requires a value" >&2; exit 2; }
            DB_SECRET="$2"
            shift 2
            ;;
        --db-host)
            [[ $# -ge 2 ]] || { echo "--db-host requires a value" >&2; exit 2; }
            DB_HOST="$2"
            shift 2
            ;;
        --db-port)
            [[ $# -ge 2 ]] || { echo "--db-port requires a value" >&2; exit 2; }
            DB_PORT="$2"
            shift 2
            ;;
        --image-pull-secret)
            [[ $# -ge 2 ]] || { echo "--image-pull-secret requires a value" >&2; exit 2; }
            IMAGE_PULL_SECRET="$2"
            shift 2
            ;;
        --timeout)
            [[ $# -ge 2 ]] || { echo "--timeout requires a value" >&2; exit 2; }
            TIMEOUT="$2"
            shift 2
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ -z "$IMAGE" || -z "$CONTEXT" ]]; then
    echo "Both --image and --context are required." >&2
    usage >&2
    exit 2
fi
if [[ ! "$IMAGE" =~ ^[A-Za-z0-9._:/@-]+$ ]]; then
    echo "Image reference contains unsupported characters." >&2
    exit 2
fi
if [[ ! "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ \
    || ! "$DB_SECRET" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]]; then
    echo "Namespace and Secret names must be valid lowercase Kubernetes names." >&2
    exit 2
fi
if [[ ! "$DB_HOST" =~ ^[A-Za-z0-9.-]+$ || ! "$DB_PORT" =~ ^[0-9]+$ ]]; then
    echo "Database host or port is invalid." >&2
    exit 2
fi
if [[ -n "$IMAGE_PULL_SECRET" && ! "$IMAGE_PULL_SECRET" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]]; then
    echo "Image pull Secret name must be a valid lowercase Kubernetes name." >&2
    exit 2
fi

if command -v oc >/dev/null 2>&1; then
    KUBE_CLI="oc"
elif command -v kubectl >/dev/null 2>&1; then
    KUBE_CLI="kubectl"
else
    echo "Required command not found: oc or kubectl" >&2
    exit 1
fi

"$KUBE_CLI" get secret "$DB_SECRET" --context "$CONTEXT" -n "$NAMESPACE" >/dev/null

PULL_SECRET_BLOCK=""
if [[ -n "$IMAGE_PULL_SECRET" ]]; then
    "$KUBE_CLI" get secret "$IMAGE_PULL_SECRET" --context "$CONTEXT" -n "$NAMESPACE" >/dev/null
    PULL_SECRET_BLOCK="      imagePullSecrets:
        - name: $IMAGE_PULL_SECRET"
fi

JOB_MANIFEST="$(mktemp)"
trap 'rm -f "$JOB_MANIFEST"' EXIT
cat > "$JOB_MANIFEST" <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  generateName: memoryhub-migrations-
  namespace: $NAMESPACE
  labels:
    app.kubernetes.io/name: memoryhub-migrations
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 900
  template:
    metadata:
      labels:
        app.kubernetes.io/name: memoryhub-migrations
    spec:
      restartPolicy: Never
$PULL_SECRET_BLOCK
      containers:
        - name: migrations
          image: $IMAGE
          imagePullPolicy: IfNotPresent
          env:
            - name: POSTGRES_USER
              valueFrom:
                secretKeyRef:
                  name: $DB_SECRET
                  key: POSTGRES_USER
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: $DB_SECRET
                  key: POSTGRES_PASSWORD
            - name: POSTGRES_DB
              valueFrom:
                secretKeyRef:
                  name: $DB_SECRET
                  key: POSTGRES_DB
            - name: MEMORYHUB_DB_HOST
              value: "$DB_HOST"
            - name: MEMORYHUB_DB_PORT
              value: "$DB_PORT"
            - name: AUTH_DB_HOST
              value: "$DB_HOST"
            - name: AUTH_DB_PORT
              value: "$DB_PORT"
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              cpu: 500m
              memory: 512Mi
EOF

JOB_NAME="$("$KUBE_CLI" create -f "$JOB_MANIFEST" --context "$CONTEXT" -n "$NAMESPACE" \
    -o jsonpath='{.metadata.name}')"
JOB_REF="job/$JOB_NAME"
echo "Created $JOB_REF in namespace $NAMESPACE. Waiting for both migration sets..."

if ! "$KUBE_CLI" wait --for=condition=complete "$JOB_REF" --context "$CONTEXT" \
    -n "$NAMESPACE" --timeout="$TIMEOUT"; then
    echo "Migration Job did not complete successfully. Job logs:" >&2
    "$KUBE_CLI" logs "$JOB_REF" --context "$CONTEXT" -n "$NAMESPACE" >&2 || true
    echo "Inspect the Job before retrying: $KUBE_CLI describe $JOB_REF --context $CONTEXT -n $NAMESPACE" >&2
    exit 1
fi

"$KUBE_CLI" logs "$JOB_REF" --context "$CONTEXT" -n "$NAMESPACE"
echo "Migrations completed. Job retained as $JOB_REF for inspection."
