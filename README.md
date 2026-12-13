# Olist E-commerce Analysis: Growth, Customers and Delivery


An end-to-end analysis of about 100,000 orders from Olist, a Brazilian online marketplace (2016 to 2018). I cleaned the data in Python, answered business questions in PostgreSQL, and built a 5-page Power BI dashboard. Every number in the dashboard was checked against a SQL query.

**Tools:** Python (pandas, matplotlib, seaborn, scikit-learn), PostgreSQL, Power BI (DAX)

## Business problem

Olist wants to grow, but three questions were open:

1. Is growth coming from more orders or from bigger orders?
2. Why do customers not come back?
3. Where does delivery go wrong, and what does it cost in customer reviews?

## Key findings

| Area | Finding |
|---|---|
| Size | GMV is R$16.01M from 99,441 orders. Average order value is R$160.99. |
| Growth | GMV grew through 2017 while the average order value stayed roughly flat. Growth came from more orders, not bigger baskets. |
| Retention | 96.9% of customers (93,098 of 96,095) bought only once. Repeat customers are 3.1% of customers (2,997) but bring 5.9% of GMV. |
| Customer value | One-time buyers bring 94.1% of GMV. A repeat customer spends about R$315 on average, a one-time customer about R$162. |
| Churn | Among customers with at least 281 days of history, only 2.62% placed another order. Month-by-month retention stays below 1% in every cohort. |
| Delivery time | Customers are shown an estimated delivery of 23.7 days on average, but delivery takes 12.1 days. The estimate is padded by about 11.6 days. |
| Reviews | Average review is 4.29 for on-time orders and 1.73 for orders more than 7 days late. |
| Location | Sao Paulo and Rio de Janeiro have the most late orders by volume (12.0% and 10.0% of late orders). The late rate is highest in north-east states (for example Alagoas 23.9%). Cross-state items take 14.6 days vs 7.5 days within the same state. |
| Sellers | 3,095 sellers; the top 10 hold only 13.1% of item sales. The 10 sellers with the highest late rate (100+ delivered items) deliver late 17% to 25% of the time. |
| Freight and payment | Freight is 16.6% of item sales overall, and 20% to 26% in several north and north-east states. Credit card is 78.3% of payment value and boleto 17.9%. |

## Recommendations (ideas to test, not proven by this data)

- Send a coupon or reminder to one-time big spenders soon after delivery, and run an A/B test before scaling it.
- Test regional fulfilment hubs for high-volume late routes and distant states.
- Review how delivery estimates are set, because a padded estimate makes the on-time rate look better than the real experience.
- Add a late-rate limit for sellers and review the sellers above it first.

## Dashboard (Power BI)

| Page | Question it answers |
|---|---|
| Overview | How big is the business and how healthy are customers and delivery? |
| Customers and Retention | Why do customers not come back? (RFM segments, one-time vs repeat, cohort repeat rate) |
| Delivery and Customer Experience | Where does delivery fail and what does it cost in reviews? |
| Sellers and Payments | Who drives item sales and how do customers pay? |
| Seller Quality | Which sellers hurt delivery and reviews? |

Screenshots: `images/page1_overview.png`, `images/page2_customers.png`, `images/page3_delivery.png`, `images/page4_sellers.png`, `images/page5_seller_quality.png`

## How I worked

1. **Python (data cleaning):** checked missing values, duplicates, data types and outliers. Orders that look wrong (for example marked delivered but with no delivery date) were **flagged, not deleted** (`is_data_anomaly`) and are left out of the delivery numbers. Built order funnel flags, RFM segments, cohorts and a 281-day churn view.
2. **PostgreSQL:** loaded the cleaned tables, added primary and foreign keys, and answered the business questions (revenue trend, states, delivery, categories, sellers, repeat customers). Each question has a query, an insight and a recommended action.
3. **Power BI:** built the data model and DAX measures, then reconciled every card and chart with a SQL query (Part C of the SQL file).

## Metric definitions

- **GMV** = total payment value of all orders. Olist is a marketplace, so its own revenue is a commission that is not in the data. That is why I say GMV and not revenue.
- **Item sales** = sum of item prices, without freight.
- **Customer** = `customer_unique_id`. The column `customer_id` changes with every order, so it cannot be used to count people.
- **Repeat customer** = a customer with 2 or more orders. 28% of repeat customers placed all their orders on the same day.
- **Late delivery** = delivered after the estimated delivery time. The dashboard compares full timestamps (stricter, 8.11% of delivered orders). The SQL file, Topic 3, compares calendar dates (6.8%), so an order delivered on the estimated day counts as on time there.
- **Locked GMV** = GMV of orders that were not delivered (3.66% of GMV).

## Repository structure

```
olist-ecommerce-analysis/
├── README.md
├── notebooks/olistcleaning_clean.ipynb     # cleaning, EDA, RFM, cohorts, churn
├── sql/olist_business_questions.sql        # setup, business questions, Power BI checks
├── dashboard/olist_dashboard.pbix          # Power BI file (or a link, see below)
├── images/                                 # dashboard screenshots
└── reports/olist_dashboard.pdf             # dashboard exported as PDF
```

The dataset is not included because it is large. Download it from Kaggle: "Brazilian E-Commerce Public Dataset by Olist".

## How to run

1. Download the Kaggle CSV files and update the paths in the first cells of the notebook.
2. Run the notebook. The last section loads the cleaned tables into a PostgreSQL database named `olist_db`.
3. Run `sql/olist_business_questions.sql` in PostgreSQL (Part A first, then Part B and C).
4. Open the Power BI file and point the data source to your `olist_db`.

## Limitations

- GMV includes freight and covers all order statuses. Olist's commission and profit are not in the data.
- Churn, retention and customer value use about 2 years of history, so recent customers had less time to return.
- The findings show association, not cause. For example, late deliveries go with low reviews, but this data cannot prove they are the only reason.
- Seller late rate is not adjusted for the distance to the customer.

## Author

[Richa Kumari] | [www.linkedin.com/in/richa-kumari-6270a4327]| [kumariricha2123@gmail.com ]
