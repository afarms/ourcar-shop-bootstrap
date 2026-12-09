locals {
  queue_names = toset([
    "orchestrator-command-queue",
    "vehicle-inventory-command-queue",
    "sales-command-queue",
    "payment-command-queue",
    "notification-command-queue",
  ])
  notification_queue_name = "notification-command-queue"
}
