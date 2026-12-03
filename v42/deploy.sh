#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || ! ${2:-} =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/32$ ]]; then
    printf 'Användning: bash %s NYCKELNAMN DIN_PUBLIKA_IPV4/32\n' "$0" >&2
    exit 2
fi

region=${AWS_REGION:-eu-north-1}
key_name=$1
ssh_cidr=$2
project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
group_name=novatrix-v42-web-sg
export AWS_PAGER=""

aws_in_region() {
    aws --region "$region" "$@"
}

if ! active_free_plan=$(aws --region us-east-1 freetier get-account-plan-state \
    --query 'accountPlanType == `"FREE"` && accountPlanStatus == `"ACTIVE"` && accountPlanRemainingCredits.amount > `0`' \
    --output json) || [[ "$active_free_plan" != true ]]; then
    printf 'Avbryter: kan inte bekräfta en aktiv AWS Free plan med kvarvarande krediter.\n' >&2
    exit 1
fi

# Kontrollera förutsättningarna innan vi skapar något.
aws_in_region ec2 describe-key-pairs --key-names "$key_name" >/dev/null
subnet_id=$(aws_in_region ec2 describe-subnets \
    --filters Name=default-for-az,Values=true Name=state,Values=available \
    --query 'sort_by(Subnets[?MapPublicIpOnLaunch], &AvailabilityZone)[0].SubnetId' --output text)
if [[ -z "$subnet_id" || "$subnet_id" == None ]]; then
    printf 'Det saknas ett tillgängligt standardsubnät med publik IPv4 i %s.\n' "$region" >&2
    exit 1
fi
vpc_id=$(aws_in_region ec2 describe-subnets --subnet-ids "$subnet_id" \
    --query 'Subnets[0].VpcId' --output text)

# Ett fast gruppnamn i VPC:t förhindrar att ett extra exemplar skapas vid omkörning.
group_id=$(aws_in_region ec2 create-security-group --group-name "$group_name" \
    --description 'Novatrix v42: public HTTP and restricted SSH' --vpc-id "$vpc_id" \
    --query 'GroupId' --output text)
printf 'Security group: %s (%s)\n' "$group_id" "$region"
aws_in_region ec2 authorize-security-group-ingress --group-id "$group_id" \
    --protocol tcp --port 22 --cidr "$ssh_cidr" >/dev/null
aws_in_region ec2 authorize-security-group-ingress --group-id "$group_id" \
    --protocol tcp --port 80 --cidr 0.0.0.0/0 >/dev/null

# AWS löser AMI-referensen i den valda regionen.
instance_id=$(aws_in_region ec2 run-instances \
    --image-id resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
    --instance-type t3.micro --count 1 --key-name "$key_name" \
    --subnet-id "$subnet_id" --security-group-ids "$group_id" --associate-public-ip-address \
    --metadata-options HttpTokens=required --credit-specification CpuCredits=standard \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=novatrix-web},{Key=CourseWeek,Value=v42}]' \
    --user-data "file://$project_dir/user-data.sh" \
    --query 'Instances[0].InstanceId' --output text)
printf 'EC2-instans: %s\n' "$instance_id"
aws_in_region ec2 wait instance-running --instance-ids "$instance_id"
public_ip=$(aws_in_region ec2 describe-instances --instance-ids "$instance_id" \
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
if [[ -z "$public_ip" || "$public_ip" == None ]]; then
    printf 'Instansen körs. Kontrollera publik IPv4 i EC2 innan du testar.\n' >&2
    exit 1
fi
printf 'Webbadress efter att user data är klar: http://%s/\n' "$public_ip"
