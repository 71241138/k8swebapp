#!/bin/bash
set -euo pipefail

# ====== EDIT BAGIAN INI ======
REGION=us-east-1
KEY_NAME=vockey
INSTANCE_TYPE=t3.medium
REPO_URL=https://github.com/71241138/k8swebapp.git
DOCKER_IMAGE=valennky/taskmanager-app:latest
EMAIL=valentino.kevin@ti.ukdw.ac.id
# =============================

export AWS_DEFAULT_REGION=$REGION

# AMI Ubuntu 22.04 terbaru
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/canonical/ubuntu/server/22.04/stable/current/amd64/hvm/ebs-gp2/ami-id \
  --query Parameter.Value --output text)

# Security group: buka port 22, 80, 443
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true \
  --query 'Vpcs[0].VpcId' --output text)
SG_ID=$(aws ec2 create-security-group --group-name k8s-web-sg-$RANDOM \
  --description "web k8s" --vpc-id $VPC_ID --query GroupId --output text)
for PORT in 22 80 443; do
  aws ec2 authorize-security-group-ingress --group-id $SG_ID \
    --protocol tcp --port $PORT --cidr 0.0.0.0/0
done

# Elastic IP -> menentukan domain
ALLOC_ID=$(aws ec2 allocate-address --domain vpc --query AllocationId --output text)
EIP=$(aws ec2 describe-addresses --allocation-ids $ALLOC_ID \
  --query 'Addresses[0].PublicIp' --output text)
DOMAIN="${EIP}.sslip.io"
echo "Domain: $DOMAIN"

# User-data: dijalankan otomatis saat EC2 pertama kali menyala
cat > userdata.sh <<EOF
#!/bin/bash
apt-get update -y && apt-get install -y git
git clone $REPO_URL /opt/app
DOMAIN=$DOMAIN EMAIL=$EMAIL DOCKER_IMAGE=$DOCKER_IMAGE bash /opt/app/scripts/bootstrap.sh
EOF

INSTANCE_ID=$(aws ec2 run-instances \
  --image-id $AMI_ID --instance-type $INSTANCE_TYPE \
  --key-name $KEY_NAME --security-group-ids $SG_ID \
  --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=20}' \
  --user-data file://userdata.sh \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=k8s-minikube}]' \
  --query 'Instances[0].InstanceId' --output text)

aws ec2 wait instance-running --instance-ids $INSTANCE_ID
aws ec2 associate-address --instance-id $INSTANCE_ID --allocation-id $ALLOC_ID

echo "EC2 dibuat: $INSTANCE_ID"
echo "Tunggu sekitar 10 menit, lalu buka: https://$DOMAIN"
