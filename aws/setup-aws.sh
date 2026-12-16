#!/usr/bin/env bash

set -euo pipefail

#set env. variable
REGION="${AWS_DEFAULT_REGION:-$(aws configure get region)}"
KEY_NAME="voting-app-key"
SG_NAME="voting-app-sg"
INSTANCE_TYPE="t3.micro"


# 1) Create Repo in ECR
for svc in vote result worker ; do
    aws ecr describe-repositories --repository-names "voting-$svc" --region "$REGION" > /dev/null 2>&1 \
        || aws ecr create-repository --repository-name "voting-$svc" --region "$REGION" > /dev/null 
    echo "ECR repo created: voting-$svc"
done

# 2) Create key pair
if ! aws ec2 describe-key-pairs --key-names "$KEY_NAME" --region "$REGION" > /dev/null 2>&1; then
    rm -f "$KEY_NAME.pem"
    aws ec2 create-key-pair --key-name "$KEY_NAME" --region "$REGION" \
        --query 'KeyMaterial' --output text > "$KEY_NAME.pem"
    chmod 400 "$KEY_NAME.pem"
    echo "Key pair created: $KEY_NAME"
else
    if [ ! -s "$KEY_NAME.pem" ]; then
        echo "Key pair '$KEY_NAME' exists in AWS but $KEY_NAME.pem is missing or empty here."
        echo "Delete it and rerun:  aws ec2 delete-key-pair --key-name $KEY_NAME --region $REGION"
        exit 1
    fi
    echo "Key pair already exists: $KEY_NAME"
fi

# 3) Create SG and place 3 inbound rules for ports 22, 5000, 5001
VPC_ID=$(aws ec2 describe-vpcs --region "$REGION" --filters  Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)

SG_ID=$(aws ec2 create-security-group --region "$REGION" --group-name "$SG_NAME" --description "Security group for voting-app" --vpc-id "$VPC_ID" --query 'GroupId' --output text)

for port in 22 5000 5001 ; do
    aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port "$port" --cidr 0.0.0.0/0 --region "$REGION" > /dev/null
done
echo "Security Group created: $SG_ID (with port 22, 5000, 5001)"

# 4) Create AMI Image
AMI_ID=$(aws ssm get-parameter --region "$REGION" --name /aws/service/canonical/ubuntu/server/26.04/stable/current/amd64/hvm/ebs-gp3/ami-id --query 'Parameter.Value' --output text)

cat > /tmp/userdata.sh <<'EOF'
#!/usr/bin/env bash
apt-get update && apt-get install -y docker.io docker-compose-v2 git
usermod -aG docker ubuntu && newgrp docker
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
EOF

# 5) Create EC2 instance
INSTANCE_ID=$(aws ec2 run-instances --region "$REGION" --image-id "$AMI_ID" --instance-type "$INSTANCE_TYPE" \
    --key-name "$KEY_NAME" --security-group-ids "$SG_ID" --associate-public-ip-address --user-data file:///tmp/userdata.sh \
    --query 'Instances[0].InstanceId' --output text --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=voting-app}]')

aws ec2 wait instance-running --region "$REGION" --instance-ids "$INSTANCE_ID"

# 6) Get public Ip address of instance
PUBLIC_IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)

# Print the values:
echo "Instances: $INSTANCE_ID"
echo "Public IP: $PUBLIC_IP"
echo "EC2_USER: "
echo "EC2_SSH_KEY: cat $KEY_NAME.pem"
echo "Wait for 2-3 minutes to set up instances successfully"