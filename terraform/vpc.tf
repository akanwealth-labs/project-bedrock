locals {
  azs = ["us-east-1a", "us-east-1b"]

  public_subnets  = { "us-east-1a" = "10.0.0.0/24", "us-east-1b" = "10.0.1.0/24" }
  private_subnets = { "us-east-1a" = "10.0.16.0/20", "us-east-1b" = "10.0.32.0/20" }
}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "project-bedrock-vpc" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "project-bedrock-igw" }
}

# Public subnets: the ALB and the NAT gateway live here.
resource "aws_subnet" "public" {
  for_each = local.public_subnets

  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = true

  tags = {
    Name                     = "project-bedrock-public-${each.key}"
    "kubernetes.io/role/elb" = "1"
  }
}

# Private subnets: EKS nodes (and their pod IPs) and ElastiCache. /20 leaves
# room for the VPC CNI, which gives every pod its own VPC address.
resource "aws_subnet" "private" {
  for_each = local.private_subnets

  vpc_id            = aws_vpc.main.id
  availability_zone = each.key
  cidr_block        = each.value

  tags = {
    Name                              = "project-bedrock-private-${each.key}"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# Exactly one NAT gateway (cost over AZ redundancy).
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "project-bedrock-nat-eip" }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public["us-east-1a"].id
  tags          = { Name = "project-bedrock-nat" }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "project-bedrock-public-rt" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "project-bedrock-private-rt" }
}

resource "aws_route" "private_nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main.id
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}
