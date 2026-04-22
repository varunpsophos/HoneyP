terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

resource "aws_vpc" "honeypot" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-vpc"
  })
}

resource "aws_subnet" "honeypot_public" {
  vpc_id                  = aws_vpc.honeypot.id
  cidr_block              = var.public_subnet_cidr
  map_public_ip_on_launch = true

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-public"
  })
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.honeypot.id

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-igw"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.honeypot.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-public-rt"
  })
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.honeypot_public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "honeypot_edge" {
  name        = "${var.name_prefix}-edge"
  description = "Honeypot ingress/egress — tighten egress in production"
  vpc_id      = aws_vpc.honeypot.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.ingress_cidrs
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = var.ingress_cidrs
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = var.ingress_cidrs
  }

  egress {
    description      = "Syslog to SIEM / collector"
    from_port        = 514
    to_port          = 514
    protocol         = "udp"
    cidr_blocks      = [var.siem_cidr]
    ipv6_cidr_blocks = []
  }

  # Production: replace with explicit egress to patch mirror, DNS, NTP only.
  egress {
    description = "TEMP all egress — lock down before production"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = var.unrestricted_egress_cidrs
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-sg"
  })
}
