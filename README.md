## Azure CLI commands
#### List Azure account details
```
az account show -o table
```
#### Create a service principle for terraform
##### Login to the Azure 
```
az Login
```
##### Set the subscription you want Terraform to use.
```
az account set --subscription "<SUBSCRIPTION_ID>"
```
##### Create the service principle
```
az ad sp create-for-rbac --name "terrafrom-sp" --role="Contributor" --scopes="/subcriptions/<SUBSCRIPTION_ID>" --sdk-auth
```
##### Copy the output details and populate the terraform code.