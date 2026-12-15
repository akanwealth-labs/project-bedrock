"""Draws ../architecture.png. Run: pip install diagrams (needs Graphviz), then python docs/architecture.py"""
from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import EKS, EC2, ECR
from diagrams.aws.database import ElastiCache
from diagrams.aws.management import Cloudwatch
from diagrams.aws.network import ALB, NATGateway, InternetGateway
from diagrams.aws.security import IAMRole, SecretsManager
from diagrams.aws.general import Users
from diagrams.onprem.ci import GithubActions
from diagrams.onprem.monitoring import Grafana, Prometheus
from diagrams.k8s.network import Ing

graph = {"fontsize": "20", "pad": "0.6", "nodesep": "0.7", "ranksep": "0.9"}

with Diagram("Project Bedrock: Online Boutique on Amazon EKS (us-east-1)",
             filename="architecture", outformat="png", show=False,
             direction="LR", graph_attr=graph):
    users = Users("Shoppers")

    with Cluster("GitHub"):
        gha = GithubActions("GitHub Actions\nterraform.yml / deploy.yml")

    with Cluster("AWS account - us-east-1"):
        oidc = IAMRole("bedrock-github-actions\n(OIDC role)")
        ecr = ECR("ECR x11\nproject-bedrock/<service>")
        secret = SecretsManager("project-bedrock/cart-redis")
        logs = Cloudwatch("CloudWatch Logs\napi / audit / authenticator")
        lbc_role = IAMRole("bedrock-lbc\n(Pod Identity)")

        with Cluster("VPC project-bedrock-vpc 10.0.0.0/16"):
            igw = InternetGateway("Internet gateway")

            with Cluster("us-east-1a"):
                with Cluster("Public 10.0.0.0/24"):
                    nat = NATGateway("NAT gateway (1)")
                    alb_a = ALB("ALB")
                with Cluster("Private 10.0.16.0/20"):
                    node_a = EC2("node t3.medium")
                    redis = ElastiCache("bedrock-cart-redis\ncache.t4g.micro")

            with Cluster("us-east-1b"):
                with Cluster("Public 10.0.1.0/24"):
                    alb_b = ALB("ALB")
                with Cluster("Private 10.0.32.0/20"):
                    node_b = EC2("nodes t3.medium")

            with Cluster("EKS project-bedrock-cluster 1.37\nnode group bedrock-nodes (3 x t3.medium, AL2023)"):
                eks = EKS("control plane")
                ing = Ing("boutique-ingress")
                with Cluster("online-boutique: 11 services"):
                    app = EKS("frontend, cart, checkout,\n... loadgenerator")
                with Cluster("monitoring (kps)"):
                    prom = Prometheus("Prometheus")
                    graf = Grafana("Grafana")

    users >> Edge(label="HTTP :80") >> igw >> [alb_a, alb_b]
    [alb_a, alb_b] >> Edge(label="IP targets") >> app
    ing >> Edge(style="dashed", label="LB controller") >> alb_a
    lbc_role >> Edge(style="dashed") >> ing
    app >> Edge(label="Redis 6379") >> redis
    [node_a, node_b] >> Edge(style="dotted", label="egress") >> nat
    eks - Edge(style="dotted") - [node_a, node_b]
    gha >> Edge(label="OIDC AssumeRoleWithWebIdentity") >> oidc
    oidc >> Edge(label="push images") >> ecr
    oidc >> Edge(label="helm upgrade") >> eks
    oidc >> Edge(style="dashed", label="read") >> secret
    ecr >> Edge(style="dashed", label="pull") >> node_a
    eks >> Edge(style="dotted") >> logs
    prom >> graf
