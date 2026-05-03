#!/bin/bash
exec > /var/log/user-data.log 2>&1
set -x

# 1. System Setup
dnf update -y
dnf install -y nginx git unzip
curl -fsSL https://rpm.nodesource.com/setup_20.x | bash -
dnf install -y nodejs
npm install -g pm2

# 2. Directory Setup
mkdir -p /home/ec2-user/app
cd /home/ec2-user/app

# 3. Create Index
cat > index.html << 'EOF'
<!DOCTYPE html>
<html><body>
    <h1>Module 07 Serverless Upload</h1>
    <form method="post" enctype="multipart/form-data" action="/upload">
        Name: <input type="text" name="name"/><br>
        Email: <input type="text" name="email"/><br>
        Phone: <input type="text" name="phone"/><br>
        File: <input type="file" name="uploadFile"/><br>
        <input type="submit" value="Upload"/>
    </form>
</body></html>
EOF

# 4. Create app.js (Frontend Only)
# I removed SQS and SNS logic here because S3 triggers Lambda
cat > app.js << 'EOF'
const express = require('express');
const app = express();
const multer = require("multer");
const multerS3 = require("multer-s3");
const { S3Client, ListBucketsCommand } = require('@aws-sdk/client-s3');
const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, PutCommand } = require("@aws-sdk/lib-dynamodb");

const REGION = "us-east-2"; 
const s3 = new S3Client({ region: REGION });
const ddbClient = new DynamoDBClient({ region: REGION });
const docClient = DynamoDBDocumentClient.from(ddbClient);

app.use(express.urlencoded({ extended: true }));

const upload = multer({
    storage: multerS3({
        s3: s3,
        bucket: async (req, file, cb) => {
            const data = await s3.send(new ListBucketsCommand({}));
            // Finds your raw bucket dynamically
            const bucket = data.Buckets.find(b => b.Name.includes("raw")).Name;
            cb(null, bucket);
        },
        key: (req, file, cb) => cb(null, file.originalname)
    })
});

app.post("/upload", upload.array("uploadFile", 1), async (req, res) => {
    try {
        const filename = req.files[0].originalname;
        
        // 1. Initial DynamoDB Entry (The Lambda will update this later)
        await docClient.send(new PutCommand({
            TableName: "company",
            Item: {
                RecordNumber: filename, // Using filename as key to match Lambda logic
                CustomerName: req.body.name,
                Email: req.body.email,
                Stat: 0,
                RAWS3URL: "processing"
            }
        }));

        res.send("<h1>Success!</h1><p>File uploaded. Lambda is now processing it.</p>");
    } catch (err) {
        res.status(500).send(err.message);
    }
});

app.get("/", (req, res) => res.sendFile(__dirname + "/index.html"));
app.listen(3000);
EOF

# 5. Dependencies
npm init -y
npm install express multer multer-s3 @aws-sdk/client-s3 @aws-sdk/client-dynamodb @aws-sdk/lib-dynamodb

# 6. Nginx config
cat > /etc/nginx/conf.d/node_app.conf << 'EOF'
server {
    listen 80;
    location / {
        proxy_pass http://localhost:3000;
        proxy_set_header Host $host;
    }
}
EOF
rm -f /etc/nginx/conf.d/default.conf
systemctl restart nginx
systemctl enable nginx

# 7. Final Start
chown -R ec2-user:ec2-user /home/ec2-user/app
sudo -u ec2-user pm2 delete all || true
sudo -u ec2-user pm2 start /home/ec2-user/app/app.js --name "web-app"
sudo -u ec2-user pm2 save