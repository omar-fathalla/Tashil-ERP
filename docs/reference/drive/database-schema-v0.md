> **Historical source (exported from the owner's Google Drive folder "Tashil ERP" on 2026-12-14).**
> Kept for context only. Where it disagrees with `docs/database/core-schema.md`, `docs/decisions.md` or `docs/design-system.md`, those win.

# Tashil ERP - Database Schema (Drift)

## Tables

### Categories
- id (PK)
- name
- description
- createdAt

### Products
- id (PK)
- barcode (unique, nullable)
- name
- nameAr
- categoryId (FK)
- costPrice
- sellingPrice
- currentStock
- minStock
- unit
- isActive
- createdAt / updatedAt

### StockMovements
- id (PK)
- productId (FK)
- type: IN | OUT | ADJUST
- quantity
- unitCost
- referenceType: SALE | PURCHASE | ADJUST | RETURN
- referenceId
- note
- createdAt

### Sales
- id (PK)
- invoiceNumber (unique)
- date
- subTotal, discount, tax, total
- paymentMethod
- status
- customerName
- notes

### SaleItems
- id (PK)
- saleId (FK)
- productId (FK)
- productName (snapshot)
- quantity
- unitPrice
- total
- costPrice (snapshot)

### Purchases (Goods Receipt)
- id (PK)
- referenceNumber
- date
- supplierName
- total
- notes

### PurchaseItems
- id (PK)
- purchaseId (FK)
- productId (FK)
- quantity
- unitCost
- total

## Rules
- Always update Products.currentStock + insert StockMovement in the same transaction
- Use snapshots in SaleItems for historical accuracy
- Offline-First
